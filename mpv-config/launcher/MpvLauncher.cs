using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32.SafeHandles;

internal static class MpvLauncher
{
    private const string PipeName = "HEDGLEN-mpv-9d1de3a7";
    private const string MutexName = @"Local\" + PipeName;
    private static readonly string MpvPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "MPV Player", "mpv.exe");

    [DllImport("kernel32.dll")]
    private static extern bool GetNamedPipeServerProcessId(SafePipeHandle pipe, out int processId);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool ShowWindowAsync(IntPtr window, int command);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            string[] files = args.Where(file => !string.IsNullOrEmpty(file))
                .Select(file => file.Contains("://") ? file : Path.GetFullPath(file)).ToArray();
            using (var gate = new Mutex(false, MutexName))
            {
                try
                {
                    if (!gate.WaitOne(TimeSpan.FromSeconds(20)))
                        throw new IOException("Another mpv launch is taking longer than expected.");
                }
                catch (AbandonedMutexException)
                {
                    // Windows transferred ownership after a launcher exited.
                }

                try
                {
                    // Explorer starts one launcher per selected file. Launches that
                    // follow each other closely form one batch: the first replaces
                    // what is playing, the rest are queued after it.
                    int batchIndex = NextBatchIndex();
                    using (var pipe = Connect(200))
                    {
                        if (pipe != null)
                        {
                            LoadFiles(pipe, files, batchIndex);
                            ActivateWindow(pipe);
                            MarkLaunch(batchIndex);
                            return 0;
                        }
                    }

                    StartMpv(files);
                    MarkLaunch(0);
                }
                finally
                {
                    gate.ReleaseMutex();
                }
            }
            return 0;
        }
        catch (Exception error)
        {
#if DEBUG
            Console.Error.WriteLine(error);
#else
            MessageBox.Show(error.Message, "MPV Player", MessageBoxButtons.OK, MessageBoxIcon.Error);
#endif
            return 1;
        }
    }

    private static NamedPipeClientStream Connect(int timeout)
    {
        var pipe = new NamedPipeClientStream(".", PipeName, PipeDirection.InOut,
            PipeOptions.Asynchronous, TokenImpersonationLevel.Identification);
        try
        {
            pipe.Connect(timeout);
            return pipe;
        }
        catch (TimeoutException)
        {
            pipe.Dispose();
            return null;
        }
        catch
        {
            pipe.Dispose();
            throw;
        }
    }

    // Holds only the time and position of the last launch, no file names.
    private static readonly string BatchStatePath = Path.Combine(Path.GetTempPath(), "mpv-launcher-batch.txt");
    private static readonly TimeSpan BatchWindow = TimeSpan.FromSeconds(2);

    private static int NextBatchIndex()
    {
        try
        {
            string[] parts = File.ReadAllText(BatchStatePath).Trim().Split(' ');
            long ticks;
            int index;
            if (parts.Length == 2 && long.TryParse(parts[0], out ticks) && int.TryParse(parts[1], out index)
                && DateTime.UtcNow.Ticks - ticks >= 0 && DateTime.UtcNow.Ticks - ticks < BatchWindow.Ticks)
                return index + 1;
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return 0;
    }

    private static void MarkLaunch(int batchIndex)
    {
        try { File.WriteAllText(BatchStatePath, DateTime.UtcNow.Ticks + " " + batchIndex); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static void LoadFiles(NamedPipeClientStream pipe, string[] files, int batchIndex)
    {
        var json = new JavaScriptSerializer();
        var commands = new List<string[]>();
        // Second file of a batch: drop the folder playlist that the first file
        // queued, so the playlist holds just the selected files.
        if (batchIndex == 1 && files.Length > 0)
            commands.Add(new[] { "playlist-clear" });
        for (int index = 0; index < files.Length; index++)
            commands.Add(new[] { "loadfile", files[index], index == 0 && batchIndex == 0 ? "replace" : "append" });

        using (var reader = new StreamReader(pipe, Encoding.UTF8, false, 1024, true))
        {
            for (int index = 0; index < commands.Count; index++)
            {
                string target = commands[index].Length > 1 ? commands[index][1] : "the playlist";
                string result = (string)Request(pipe, reader, json, commands[index], index + 1)["error"];
                if (result != "success")
                    throw new IOException("mpv could not open " + target + " (" + result + ").");
            }
        }
    }

    // Sends one IPC command and returns mpv's reply to it (other lines are events).
    private static Dictionary<string, object> Request(NamedPipeClientStream pipe, StreamReader reader,
        JavaScriptSerializer json, string[] command, int requestId)
    {
        string request = json.Serialize(new { command = command, request_id = requestId });
        byte[] bytes = Encoding.UTF8.GetBytes(request + "\n");
        if (!pipe.WriteAsync(bytes, 0, bytes.Length).Wait(TimeSpan.FromSeconds(5)))
            throw new IOException("The existing mpv window did not accept the file.");

        var timeout = Stopwatch.StartNew();
        while (true)
        {
            var remaining = TimeSpan.FromSeconds(5) - timeout.Elapsed;
            var read = reader.ReadLineAsync();
            if (remaining <= TimeSpan.Zero || !read.Wait(remaining) || read.Result == null)
                throw new IOException("The existing mpv window did not acknowledge the file.");

            var reply = json.Deserialize<Dictionary<string, object>>(read.Result);
            object id;
            if (reply.TryGetValue("request_id", out id) && Equals(id, requestId))
                return reply;
        }
    }

    // After a cold start with one file, wait until mpv has opened it, so the
    // folder playlist it builds exists before the next launch in a batch arrives.
    private static void WaitForFirstFile(NamedPipeClientStream pipe, Process mpv)
    {
        var json = new JavaScriptSerializer();
        var timeout = Stopwatch.StartNew();
        try
        {
            using (var reader = new StreamReader(pipe, Encoding.UTF8, false, 1024, true))
            {
                for (int id = 1; !mpv.HasExited && timeout.Elapsed < TimeSpan.FromSeconds(8); id++)
                {
                    if ((string)Request(pipe, reader, json, new[] { "get_property", "file-format" }, id)["error"] == "success")
                        return;
                    Thread.Sleep(100);
                }
            }
        }
        catch (IOException)
        {
            // mpv is busy (for example compiling shaders); carry on as before.
        }
    }

    private static void StartMpv(string[] files)
    {
        var start = new ProcessStartInfo {
            FileName = MpvPath,
            Arguments = "--player-operation-mode=pseudo-gui --input-ipc-server=" + PipeName
                + (files.Length == 0 ? "" : " -- " + string.Join(" ", files.Select(QuoteArgument))),
            UseShellExecute = false
        };
        using (var mpv = Process.Start(start))
        {
            // Keep simultaneous Explorer launches serialized until mpv is accepting requests.
            var timeout = Stopwatch.StartNew();
            while (!mpv.HasExited && timeout.Elapsed < TimeSpan.FromSeconds(12))
            {
                using (var pipe = Connect(200))
                {
                    if (pipe != null)
                    {
                        if (files.Length == 1)
                            WaitForFirstFile(pipe, mpv);
                        return;
                    }
                }
            }

            throw new IOException("mpv did not finish starting. Check the player window for an error.");
        }
    }

    private static string QuoteArgument(string value)
    {
        return "\"" + Regex.Replace(value, @"(\\*)(""|$)", "$1$1$2").Replace("\"", "\\\"") + "\"";
    }

    private static void ActivateWindow(NamedPipeClientStream pipe)
    {
        int processId;
        if (!GetNamedPipeServerProcessId(pipe.SafePipeHandle, out processId))
            return;

        try
        {
            using (var mpv = Process.GetProcessById(processId))
            {
                IntPtr window = mpv.MainWindowHandle;
                if (window == IntPtr.Zero)
                    return;
                if (IsIconic(window))
                    ShowWindowAsync(window, 9); // SW_RESTORE
                SetForegroundWindow(window);
            }
        }
        catch (ArgumentException)
        {
            // mpv closed after receiving the request.
        }
    }
}
