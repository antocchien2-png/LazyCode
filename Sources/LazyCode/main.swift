import Foundation

// The same binary doubles as Claude Code's status-line hook: it records the
// rate limits Claude reports, then hands the input to the user's own status line.
let arguments = CommandLine.arguments
if arguments.count >= 2, arguments[1] == "--lazy-statusline" {
    StatusLineCapture.run(original: arguments.count > 2 ? arguments[2] : "")
    exit(0)
}

if arguments.count >= 4, arguments[1] == "--render-icon", let size = Int(arguments[3]) {
    AppIcon.writePNG(to: arguments[2], size: size)
    exit(0)
}

LazyCodeApp.main()
