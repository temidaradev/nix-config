import Quickshell.Io

// One small sysfs value, read in-process.
FileView {
    printErrors: false
    function num(fallback) { const n = parseInt(text()); return isNaN(n) ? fallback : n }
}
