using System;
using System.Diagnostics;
using System.IO;

internal static class AdultContentFilterLauncher
{
    [STAThread]
    private static void Main()
    {
        string baseDir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(baseDir, "AdultContentScanner.ps1");
        if (!File.Exists(script))
        {
            System.Windows.Forms.MessageBox.Show(
                "AdultContentScanner.ps1 is missing. Keep this EXE beside the complete offline package files.",
                "AdultcontentFilter", System.Windows.Forms.MessageBoxButtons.OK,
                System.Windows.Forms.MessageBoxIcon.Error);
            return;
        }
        var start = new ProcessStartInfo
        {
            FileName = "powershell.exe",
            Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -File \"" + script + "\"",
            WorkingDirectory = baseDir,
            UseShellExecute = true
        };
        Process.Start(start);
    }
}
