// RingLight.exe entry point.
//
// Everything else lives in RingLight.cs, which is the same source the script version
// (RingLight.ps1, on the "cmd" branch) compiles at start-up. Keeping the program in one
// file means the two versions cannot drift apart.
//
// Command line (all optional):
//   -Quit                 ask the running copy to shut down cleanly
//   -Status               ask the running copy what it is doing and why, and open the answer
//   -Capturable           let screenshots see the light, for this run only
//   -Preview <folder>     render sample pictures to a folder; shows nothing on screen
//   -Test <folder>        run the automatic tests of the controls; writes tests.txt there, exit code 1 if any fail
//   -SelfTest <folder>    show the light on a blank backdrop for a few seconds and record timings
//   -Screen <n>           which screen -SelfTest uses (0 is the main screen)
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("RingLight")]
[assembly: AssemblyDescription("A ring of light around the screen for video calls")]
[assembly: AssemblyProduct("RingLight")]
// The version Windows shows in the file's Properties comes from App.Version, so it always matches the app.
[assembly: AssemblyVersion(RingLightApp.App.Version + ".0")]
[assembly: AssemblyFileVersion(RingLightApp.App.Version + ".0")]
[assembly: AssemblyInformationalVersion(RingLightApp.App.Version)]

namespace RingLightApp
{
    static class Program
    {
        const string Options = "-Quit, -Status, -Capturable, -Preview <folder>, -Test <folder>, -SelfTest <folder>, -Screen <n>";

        [STAThread]
        static int Main(string[] args)
        {
            // A windowed program has no console to print an error to, so a failure is logged and shown.
            try { return Run(args); }
            catch (Exception ex)
            {
                Log.Write(ex);
                MessageBox.Show("RingLight could not do that.\n\n" + ex.Message + "\n\nDetails are in " + Path.Combine(Log.Dir, "error.log"),
                    "RingLight", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 1;
            }
        }

        static int Run(string[] args)
        {
            bool capturable = false, quit = false, status = false;
            string preview = null, selfTest = null, test = null;
            int screen = 0;
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i].TrimStart('-', '/').ToLowerInvariant();
                if (a == "capturable") capturable = true;
                else if (a == "quit") quit = true;
                else if (a == "status") status = true;
                else if (a == "preview" && i + 1 < args.Length) preview = args[++i];
                else if (a == "test" && i + 1 < args.Length) test = args[++i];
                else if (a == "selftest" && i + 1 < args.Length) selfTest = args[++i];
                else if (a == "screen" && i + 1 < args.Length) int.TryParse(args[++i], out screen);
                else
                {
                    // Starting the light because of a mistyped option would be a surprise, so say so instead.
                    MessageBox.Show("RingLight does not know this option, or it is missing what goes with it:\n\n" + args[i] + "\n\nThe options are: " + Options, "RingLight");
                    return 2;
                }
            }

            if (quit) return App.SignalQuit() ? 0 : 1;
            if (status) return ShowStatus();
            if (preview != null) { preview = Path.GetFullPath(preview); Preview.Run(preview); MessageBox.Show("Pictures saved to " + preview, "RingLight"); return 0; }
            if (test != null) return Tests.Run(Path.GetFullPath(test));
            if (selfTest != null) { selfTest = Path.GetFullPath(selfTest); SelfTest.Run(selfTest, screen); MessageBox.Show("Self-test results saved to " + selfTest, "RingLight"); return 0; }

            // The quoted path is what "Start with Windows" writes to the registry.
            App.Run("\"" + Application.ExecutablePath + "\"", capturable);
            return 0;
        }

        // The status report is opened as a text file, there being no console to print it to.
        static int ShowStatus()
        {
            if (!App.SignalStatus())
            {
                MessageBox.Show("RingLight is not running.", "RingLight");
                return 1;
            }
            for (int i = 0; i < 30 && !File.Exists(App.StatusFile); i++) Thread.Sleep(100);
            if (!File.Exists(App.StatusFile))
            {
                MessageBox.Show("RingLight did not answer.", "RingLight");
                return 1;
            }
            try { Process.Start(App.StatusFile); } catch { }
            return 0;
        }
    }
}
