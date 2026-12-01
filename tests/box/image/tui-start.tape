# The start of every TUI scene's film (scene.sh puts it before the scene's play):
# the terminal's size and font, then, hidden, the herdr TUI attached to the run's
# server and its shell in the folder `tui cwd` set (@CWD@; its prompt ends
# `@NAME@ $`). Ends hidden; scene.sh
# adds Show, then play's keys. As herdr-nvim's tests/e2e/smoke/_start.tape.
Set Shell "bash"
Set FontSize 14
Set Width 1400
Set Height 800
Set TypingSpeed 40ms
Set Padding 10

Hide
Type "herdr"
Enter
Wait+Screen /spaces/
Type "cd '@CWD@' && clear"
Enter
Wait+Screen /@NAME@ \$/
Sleep 500ms
