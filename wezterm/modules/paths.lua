local wezterm = require 'wezterm'
local home = wezterm.home_dir

local function readable_file(path)
  local file = io.open(path, 'rb')
  if not file then return false end
  file:close()
  return true
end

local program_files = os.getenv('ProgramW6432') or os.getenv('ProgramFiles')
local msi = program_files and (program_files .. '/PowerShell/7/pwsh.exe')
local shell = msi and readable_file(msi) and msi or 'pwsh.exe'

local workstation = os.getenv('WORKSTATION_ROOT') or (home .. '/workstation')
if not readable_file(workstation .. '/apps.json') then
  workstation = home
end

return {
  home = home,
  workstation = workstation,
  shell = { shell, '-NoLogo' },
}
