# ---------------------------------------------------------------------------
# Helper classes (C# 5, so they compile with the .NET Framework compiler that
# Windows PowerShell 5.1 uses):
#   Dcm.Runner     - runs docker.exe without a window, reading its output on
#                    background threads into a queue the UI timer empties.
#   Dcm.Row        - one service or container in the list (raises
#                    PropertyChanged so the grid updates in place).
#   Dcm.GroupEntry - one line in the Groups pane.
#   Dcm.Finding    - one result of the compose file check.
#   Dcm.EnvEntry   - one environment variable in the Configure window.
#   Dcm.ImageInfo  - one image in the Disk usage window.
#   Dcm.MyGroupEntry - one line of My groups (my-groups.txt).
#   Dcm.Native     - dark title bars (Windows 10 20H1 and later).
# ---------------------------------------------------------------------------
if (-not ('Dcm.Native' -as [type])) {
    Add-Type -Language CSharp -ReferencedAssemblies System, System.Core -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace Dcm {
    public class Runner {
        public ConcurrentQueue<string> Lines = new ConcurrentQueue<string>();
        public Process Proc;
        public string CommandLine;
        private readonly StringBuilder _out = new StringBuilder();
        private readonly StringBuilder _err = new StringBuilder();
        private readonly object _lock = new object();
        private readonly bool _capture;
        private volatile bool _outDone;
        private volatile bool _errDone;

        // capture = true keeps stdout and stderr for the caller (quick queries);
        // capture = false streams every line to Lines as it arrives (actions, logs).
        public Runner(string exe, string[] args, string workingDir, bool capture) : this(exe, args, workingDir, capture, null) { }

        // stdinFile: a file whose bytes are fed to the program's input (used to send files over ssh).
        public Runner(string exe, string[] args, string workingDir, bool capture, string stdinFile) {
            _capture = capture;
            string joined = Join(args);
            CommandLine = "docker " + joined;
            ProcessStartInfo psi = new ProcessStartInfo(exe, joined);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = Encoding.UTF8;
            psi.StandardErrorEncoding = Encoding.UTF8;
            if (!String.IsNullOrEmpty(workingDir)) { psi.WorkingDirectory = workingDir; }
            psi.EnvironmentVariables["COMPOSE_ANSI"] = "never";
            psi.EnvironmentVariables["NO_COLOR"] = "1";
            bool feed = !String.IsNullOrEmpty(stdinFile);
            psi.RedirectStandardInput = feed;
            Proc = new Process();
            Proc.StartInfo = psi;
            Proc.OutputDataReceived += OnOut;
            Proc.ErrorDataReceived += OnErr;
            Proc.Start();
            Proc.BeginOutputReadLine();
            Proc.BeginErrorReadLine();
            if (feed) {
                Process p = Proc;
                string path = stdinFile;
                Thread t = new Thread(delegate() {
                    try {
                        using (System.IO.FileStream fs = System.IO.File.OpenRead(path)) { fs.CopyTo(p.StandardInput.BaseStream); }
                        p.StandardInput.Close();
                    } catch (Exception) { try { p.StandardInput.Close(); } catch (Exception) { /* docker may have ended already; its own error output says why */ } }   // background thread: no log here, docker's exit code and error text report it
                });
                t.IsBackground = true;
                t.Start();
            }
        }

        private void OnOut(object sender, DataReceivedEventArgs e) {
            if (e.Data == null) { _outDone = true; return; }
            if (_capture) { lock (_lock) { _out.AppendLine(e.Data); } } else { Lines.Enqueue(e.Data); }
        }

        private void OnErr(object sender, DataReceivedEventArgs e) {
            if (e.Data == null) { _errDone = true; return; }
            lock (_lock) { _err.AppendLine(e.Data); }
            if (!_capture) { Lines.Enqueue(e.Data); }
        }

        public bool IsDone { get { return _outDone && _errDone && Proc.HasExited; } }
        public int ExitCode { get { return Proc.HasExited ? Proc.ExitCode : -1; } }
        public string Output { get { lock (_lock) { return _out.ToString(); } } }
        public string Error { get { lock (_lock) { return _err.ToString(); } } }

        // docker.exe starts docker-compose.exe as a child, so end the whole tree.
        public void Kill() {
            try {
                if (Proc.HasExited) { return; }
                ProcessStartInfo k = new ProcessStartInfo("taskkill.exe", "/T /F /PID " + Proc.Id);
                k.UseShellExecute = false;
                k.CreateNoWindow = true;
                Process kp = Process.Start(k);
                kp.WaitForExit(5000);
            } catch (Exception) { /* best effort: the process may have ended on its own meanwhile */ }
        }

        // Quotes one argument the way CommandLineToArgvW reads it back.
        public static string Quote(string a) {
            if (a == null) { return "\"\""; }
            if (a.Length > 0 && a.IndexOfAny(new char[] { ' ', '\t', '"' }) < 0) { return a; }
            StringBuilder sb = new StringBuilder("\"");
            int slashes = 0;
            foreach (char c in a) {
                if (c == '\\') { slashes++; continue; }
                if (c == '"') { sb.Append('\\', slashes * 2 + 1); sb.Append('"'); slashes = 0; continue; }
                if (slashes > 0) { sb.Append('\\', slashes); slashes = 0; }
                sb.Append(c);
            }
            sb.Append('\\', slashes * 2);
            sb.Append('"');
            return sb.ToString();
        }

        public static string Join(string[] args) {
            List<string> parts = new List<string>();
            foreach (string a in args) { parts.Add(Quote(a)); }
            return String.Join(" ", parts.ToArray());
        }
    }

    public abstract class Notifier : INotifyPropertyChanged {
        public event PropertyChangedEventHandler PropertyChanged;
        private readonly Dictionary<string, object> _v = new Dictionary<string, object>();
        protected object GetValue(string name) {
            object o;
            return _v.TryGetValue(name, out o) ? o : null;
        }
        protected void SetValue(string name, object value) {
            object o;
            if (_v.TryGetValue(name, out o) && Object.Equals(o, value)) { return; }
            _v[name] = value;
            PropertyChangedEventHandler h = PropertyChanged;
            if (h != null) { h(this, new PropertyChangedEventArgs(name)); }
        }
        protected string S(string name) { return (string)GetValue(name) ?? ""; }
        protected bool B(string name) { object o = GetValue(name); return o != null && (bool)o; }
    }

    public class Row : Notifier {
        public string Service       { get { return S("Service"); }       set { SetValue("Service", value); } }
        public string ContainerName { get { return S("ContainerName"); } set { SetValue("ContainerName", value); } }
        public string Group         { get { return S("Group"); }         set { SetValue("Group", value); } }
        public string GroupSort     { get { return S("GroupSort"); }     set { SetValue("GroupSort", value); } }
        public string State         { get { return S("State"); }         set { SetValue("State", value); } }
        public string StateKey      { get { return S("StateKey"); }      set { SetValue("StateKey", value); } }
        public string StateText     { get { return S("StateText"); }     set { SetValue("StateText", value); } }
        public string Since         { get { return S("Since"); }         set { SetValue("Since", value); } }
        public string Ports         { get { return S("Ports"); }         set { SetValue("Ports", value); } }
        public string Url           { get { return S("Url"); }           set { SetValue("Url", value); SetValue("HasUrl", !String.IsNullOrEmpty(value)); } }
        public bool   HasUrl        { get { return B("HasUrl"); } }
        public string Image         { get { return S("Image"); }         set { SetValue("Image", value); } }
        public string Description   { get { return S("Description"); }   set { SetValue("Description", value); } }
        public string Note          { get { return S("Note"); }          set { SetValue("Note", value); } }
        public string ConfigHash    { get { return S("ConfigHash"); }    set { SetValue("ConfigHash", value); } }
        public string RunningHash   { get { return S("RunningHash"); }   set { SetValue("RunningHash", value); } }
        public bool   InCompose     { get { return B("InCompose"); }     set { SetValue("InCompose", value); } }
        public bool   HasContainer  { get { return B("HasContainer"); }  set { SetValue("HasContainer", value); } }
        public bool   IsRunning     { get { return B("IsRunning"); }     set { SetValue("IsRunning", value); } }
        public bool   Changed       { get { return B("Changed"); }       set { SetValue("Changed", value); } }
        public bool   Problem       { get { return B("Problem"); }       set { SetValue("Problem", value); } }
        public bool   UpdateAvailable { get { return B("UpdateAvailable"); } set { SetValue("UpdateAvailable", value); } }
        public string ColorLabel    { get { return S("ColorLabel"); }    set { SetValue("ColorLabel", value); } }
        public string IconLabel     { get { return S("IconLabel"); }     set { SetValue("IconLabel", value); } }
        public string SourceLabel   { get { return S("SourceLabel"); }   set { SetValue("SourceLabel", value); } }
        public string IconKey       { get { return S("IconKey"); }       set { SetValue("IconKey", value); } }
        public string GroupColor    { get { string c = S("GroupColor"); return c.Length > 0 ? c : "#97A3B3"; } set { SetValue("GroupColor", value); } }
        public string Initial       { get { string s = S("Service"); return s.Length > 0 ? s.Substring(0, 1).ToUpperInvariant() : "?"; } }
        public object Icon          { get { return GetValue("Icon"); }   set { SetValue("Icon", value); SetValue("HasIcon", value != null); } }
        public bool   HasIcon       { get { return B("HasIcon"); } }
    }

    public class ImageInfo {
        public string Repository { get; set; }
        public string Tag        { get; set; }
        public string Id         { get; set; }
        public string Size       { get; set; }
        public double Bytes      { get; set; }
        public string Created    { get; set; }
        public string UsedBy     { get; set; }
        public string Name       { get { return Repository == "<none>" ? "(no name)" : Repository + ":" + Tag; } }
    }

    // One line of My groups (my-groups.txt): a service name and its group.
    public class MyGroupEntry {
        public string Service { get; set; }
        public string Group   { get; set; }
    }

    public static class Native {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
        public static void DarkTitleBar(IntPtr hwnd) {
            int on = 1;
            try {
                if (DwmSetWindowAttribute(hwnd, 20, ref on, 4) != 0) { DwmSetWindowAttribute(hwnd, 19, ref on, 4); }
            } catch (Exception) { /* older Windows: no dark title bar, the light one stays */ }
        }
    }

    public class Finding {
        public string Severity { get; set; }
        public int    Line     { get; set; }
        public string Service  { get; set; }
        public string Check    { get; set; }
        public string Message  { get; set; }
        public string LineText { get { return Line > 0 ? Line.ToString() : ""; } }
        public int    Order    { get { return Severity == "Error" ? 0 : (Severity == "Warning" ? 1 : 2); } }
    }

    public class EnvEntry : Notifier {
        public string Name     { get { return S("Name"); }     set { SetValue("Name", value); Refresh(); } }
        public string Value    { get { return S("Value"); }    set { SetValue("Value", value); Refresh(); } }
        public string Original { get { return S("Original"); } set { SetValue("Original", value); Refresh(); } }
        public string Raw      { get { return S("Raw"); }      set { SetValue("Raw", value); } }
        public string VarName  { get { return S("VarName"); }  set { SetValue("VarName", value); } }
        public string From     { get { return S("From"); }     set { SetValue("From", value); } }
        public string Form     { get { return S("Form"); }     set { SetValue("Form", value); } }
        public bool   Secret   { get { return B("Secret"); }   set { SetValue("Secret", value); Refresh(); } }
        public bool   Reveal   { get { return B("Reveal"); }   set { SetValue("Reveal", value); Refresh(); } }
        public bool   IsNew    { get { return B("IsNew"); }    set { SetValue("IsNew", value); Refresh(); } }
        public bool   MoveToEnv { get { return B("MoveToEnv"); } set { SetValue("MoveToEnv", value); Refresh(); } }
        public bool   Editable { get { return B("Editable"); } set { SetValue("Editable", value); } }
        public bool   Literal  { get { return B("Literal"); }  set { SetValue("Literal", value); } }
        public bool   Missing  { get { return B("Missing"); }  set { SetValue("Missing", value); } }
        public int    Line     { get { object o = GetValue("Line"); return o == null ? -1 : (int)o; } set { SetValue("Line", value); } }
        public string Shown    { get { return S("Shown"); } }
        public string Status   { get { return S("Status"); } }
        private void Refresh() {
            string v = S("Value");
            SetValue("Shown", (B("Secret") && !B("Reveal") && v.Length > 0) ? new string('\u2022', Math.Min(12, v.Length)) : v);
            string st = "";
            if (B("IsNew")) { st = "New"; }
            else if (B("MoveToEnv")) { st = "Move to .env"; }
            else if (v != S("Original")) { st = "Changed"; }
            SetValue("Status", st);
        }
    }

    public class GroupEntry : Notifier {
        public string Key     { get { return S("Key"); }     set { SetValue("Key", value); } }
        public string Name    { get { return S("Name"); }    set { SetValue("Name", value); } }
        public string Counts  { get { return S("Counts"); }  set { SetValue("Counts", value); } }
        public bool   Problem { get { return B("Problem"); } set { SetValue("Problem", value); } }
        public bool   Special { get { return B("Special"); } set { SetValue("Special", value); } }
        public string Color   { get { string c = S("Color"); return c.Length > 0 ? c : "#97A3B3"; } set { SetValue("Color", value); } }
    }
}
'@
}

