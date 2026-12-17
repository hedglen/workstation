Local patches to third-party scripts, so an update does not lose them.

modernz-v0.3.3-local.patch  (scripts/modernz.lua, against upstream ModernZ v0.3.3)
  - Repeat button: three-way off / file / playlist (works with repeat-cycle.lua),
    and the icon lights up for both repeat file and repeat playlist.
  - Mouse wheel and middle-click are only captured over bar elements that use
    them, so the wheel works for volume over the video itself.

modernz-bookmark-marks.patch  (scripts/modernz.lua, apply after the patch above)
  - Gold pins on the seekbar for the playing file's bookmarks (bookmarker-menu.lua
    publishes them as user-data/bookmarks). Pointing at a pin shows its time and
    name; clicking it jumps exactly to the bookmark. Color: bookmark_color.

To re-apply after updating ModernZ (from the mpv config folder):
  git apply --directory=scripts patches/modernz-v0.3.3-local.patch
  git apply --directory=scripts patches/modernz-bookmark-marks.patch
If it no longer applies cleanly, the new version changed those lines; the patch
still shows what to redo by hand.