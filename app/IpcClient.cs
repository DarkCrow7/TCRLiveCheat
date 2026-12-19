using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace TCRLiveMenu;

public sealed class IpcClient
{
    public string IpcDir { get; }
    private readonly string _statePath;
    private readonly string _togglesPath;
    private readonly string _cmdPath;
    private readonly string _uiPath;
    private readonly string _errLogPath;
    private DateTime _lastErrLog = DateTime.MinValue;

    private static readonly JsonSerializerOptions JsonOpts = new()
    {
        PropertyNameCaseInsensitive = true,
        WriteIndented = false,
        NumberHandling = JsonNumberHandling.AllowReadingFromString
    };

    public IpcClient()
    {
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        IpcDir = Path.Combine(local, "TotalConflictResistance", "TCRLiveCheat", "ipc");
        Directory.CreateDirectory(IpcDir);
        _statePath = Path.Combine(IpcDir, "state.json");
        _togglesPath = Path.Combine(IpcDir, "toggles.json");
        _cmdPath = Path.Combine(IpcDir, "cmd.json");
        _uiPath = Path.Combine(IpcDir, "ui.json");
        _errLogPath = Path.Combine(IpcDir, "ui_error.log");
    }

    public static void LogErrorStatic(string context, Exception ex)
    {
        try
        {
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string dir = Path.Combine(local, "TotalConflictResistance", "TCRLiveCheat", "ipc");
            Directory.CreateDirectory(dir);
            string path = Path.Combine(dir, "ui_error.log");
            string line = $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] [{context}] {ex.GetType().Name}: {ex.Message}{Environment.NewLine}";
            File.AppendAllText(path, line);
        }
        catch
        {
            // Never throw from error logger
        }
    }

    private void LogThrottled(string context, Exception ex)
    {
        if ((DateTime.UtcNow - _lastErrLog).TotalSeconds < 5.0) return;
        _lastErrLog = DateTime.UtcNow;
        LogErrorStatic(context, ex);
    }

    public (LiveState? State, bool IsFresh) ReadState()
    {
        try
        {
            if (!File.Exists(_statePath)) return (null, false);
            using var fs = new FileStream(_statePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            using var sr = new StreamReader(fs);
            string json = sr.ReadToEnd();
            if (string.IsNullOrWhiteSpace(json)) return (null, false);
            var st = JsonSerializer.Deserialize<LiveState>(json, JsonOpts);
            if (st == null) return (null, false);
            long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
            bool fresh = st.Timestamp > 0 && Math.Abs(now - st.Timestamp) <= 12;
            return (st, fresh);
        }
        catch (Exception ex)
        {
            LogThrottled("ReadState", ex);
            return (null, false);
        }
    }

    public void SaveToggles(ToggleConfig config)
    {
        try
        {
            WriteAtomic(_togglesPath, JsonSerializer.Serialize(config, JsonOpts));
        }
        catch (Exception ex)
        {
            LogThrottled("SaveToggles", ex);
        }
    }

    public ToggleConfig LoadToggles()
    {
        try
        {
            if (!File.Exists(_togglesPath)) return new ToggleConfig();
            string json = File.ReadAllText(_togglesPath);
            return JsonSerializer.Deserialize<ToggleConfig>(json, JsonOpts) ?? new ToggleConfig();
        }
        catch (Exception ex)
        {
            LogThrottled("LoadToggles", ex);
            return new ToggleConfig();
        }
    }

    public void SendCommand(CommandPacket cmd)
    {
        try
        {
            WriteAtomic(_cmdPath, JsonSerializer.Serialize(cmd, JsonOpts));
        }
        catch (Exception ex)
        {
            LogThrottled("SendCommand", ex);
        }
    }

    public void WriteUiHeartbeat(bool visible, string tab)
    {
        try
        {
            long ts = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
            string payload = JsonSerializer.Serialize(new { visible, tab, ts }, JsonOpts);
            WriteAtomic(_uiPath, payload);
        }
        catch (Exception ex)
        {
            LogThrottled("WriteUiHeartbeat", ex);
        }
    }

    private static void WriteAtomic(string path, string content)
    {
        string tmp = $"{path}.{Environment.ProcessId}.tmp";
        for (int attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                File.WriteAllText(tmp, content);
                File.Move(tmp, path, overwrite: true);
                return;
            }
            catch (IOException) when (attempt < 2)
            {
                Thread.Sleep(25);
            }
        }
    }
}
