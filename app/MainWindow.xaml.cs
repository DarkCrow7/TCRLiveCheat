using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using WinForms = System.Windows.Forms;
using Drawing = System.Drawing;

namespace TCRLiveMenu;

public partial class MainWindow : Window
{
    private static readonly IntPtr HWND_TOPMOST = new(-1);
    private const uint SWP_NOMOVE = 0x0002;
    private const uint SWP_NOSIZE = 0x0001;
    private const uint SWP_SHOWWINDOW = 0x0040;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int x, int y, int cx, int cy, uint uFlags);

    private readonly IpcClient _ipc = new();
    private readonly DispatcherTimer _pollTimer;
    private HotkeyHelper? _hotkey;
    private WinForms.NotifyIcon? _trayIcon;
    private ToggleConfig _toggles;
    private LiveState? _state;
    private bool _suppressUiEvents;
    private bool _allowRealClose;
    private string _selectedItemId = "";
    private string _lastCitiesSignature = "";
    private string _lastToast = "";
    private DateTime _lastHeartbeat = DateTime.MinValue;

    private static readonly SolidColorBrush BrushConnected = new(Color.FromRgb(0x2D, 0xD4, 0xBF));
    private static readonly SolidColorBrush BrushWaiting = new(Color.FromRgb(0xF5, 0x9E, 0x0B));
    private static readonly SolidColorBrush BrushOffline = new(Color.FromRgb(0x6E, 0x76, 0x81));

    private static readonly List<ModeOption> TimerModes =
    [
        new("Off", "off"),
        new("Instant (1h)", "instant"),
        new("Cap 6h", "cap6"),
        new("Cap 24h", "cap24"),
        new("5x Speed", "x5"),
        new("10x Speed", "x10"),
    ];

    private static readonly List<ModeOption> BestPackOptions =
    [
        new("Auto (Match Faction)", "auto"),
        new("West / NATO Elite", "west"),
        new("East / USSR Elite", "east"),
        new("Combined (West + East)", "combined"),
    ];

    public MainWindow()
    {
        InitializeComponent();

        _toggles = _ipc.LoadToggles();

        _suppressUiEvents = true;
        ResearchModeBox.ItemsSource = TimerModes;
        ConstructModeBox.ItemsSource = TimerModes;
        ProdModeBox.ItemsSource = TimerModes;
        ResearchModeBox.SelectedValue = _toggles.ResearchMode;
        ConstructModeBox.SelectedValue = _toggles.ConstructMode;
        ProdModeBox.SelectedValue = _toggles.ProdMode;

        ChkMaxEfficiency.IsChecked = _toggles.MaxEfficiency;
        ChkInstantLaws.IsChecked = _toggles.InstantLaws;
        ChkMinPolitic.IsChecked = _toggles.MinPolitic;
        ChkMinStability.IsChecked = _toggles.MinStability;
        ChkMinAuthority.IsChecked = _toggles.MinAuthority;
        ChkMinCash.IsChecked = _toggles.MinCash;
        ChkNoFog.IsChecked = _toggles.NoFogOfWar;
        ChkGodPlayer.IsChecked = _toggles.GodPlayerDamage;
        ChkNoRecoil.IsChecked = _toggles.NoRecoil;
        ChkBoostSquad.IsChecked = _toggles.BoostSquadDamage;
        ChkWeakEnemy.IsChecked = _toggles.WeakEnemies;
        ChkUnlockResearchYear.IsChecked = _toggles.UnlockResearchYear;
        ChkUnlockWarLaws.IsChecked = _toggles.UnlockWarLaws;
        ChkFastReplenish.IsChecked = _toggles.FastReplenish;

        ResCategoryBox.ItemsSource = new List<string> { "All Categories" };
        ResCategoryBox.SelectedIndex = 0;
        ResScopeBox.ItemsSource = new List<ScopeOption>
        {
            new("Capital City ★", "__capital__"),
            new("All (Distribute)", "__all_dist__"),
            new("Each Owned City", "__each__"),
        };
        ResScopeBox.SelectedIndex = 0;
        BestPackBox.ItemsSource = BestPackOptions;
        BestPackBox.SelectedValue = "auto";
        CityScopeBox.ItemsSource = new List<ScopeOption> { new("All Owned Cities", "") };
        CityScopeBox.SelectedIndex = 0;
        _suppressUiEvents = false;

        _ipc.SaveToggles(_toggles);

        Loaded += MainWindow_Loaded;
        Closing += MainWindow_Closing;
        Closed += MainWindow_Closed;

        _pollTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(750) };
        _pollTimer.Tick += (_, _) => PollLiveState();
        _pollTimer.Start();
        SendHeartbeat(true);
        PollLiveState();
    }

    private void MainWindow_Loaded(object sender, RoutedEventArgs e)
    {
        _hotkey = new HotkeyHelper(this, ToggleOverlay);
        if (!_hotkey.IsRegistered)
            SetFooter("Note: F8 hotkey was already claimed by another app. Use the tray icon.");

        SetupTrayIcon();
        RaiseWindowTopmost();
    }

    private void SetupTrayIcon()
    {
        var menu = new WinForms.ContextMenuStrip();
        menu.Items.Add("Show / Hide (F8)", null, (_, _) => Dispatcher.Invoke(ToggleOverlay));
        menu.Items.Add(new WinForms.ToolStripSeparator());
        menu.Items.Add("Exit", null, (_, _) => Dispatcher.Invoke(() =>
        {
            _allowRealClose = true;
            Close();
        }));

        _trayIcon = new WinForms.NotifyIcon
        {
            Icon = Drawing.SystemIcons.Shield,
            Text = "TCR Live Cheat Menu (F8)",
            ContextMenuStrip = menu,
            Visible = true
        };
        _trayIcon.Click += (_, ev) =>
        {
            if (ev is WinForms.MouseEventArgs me && me.Button == WinForms.MouseButtons.Left)
                Dispatcher.Invoke(ShowAndRaise);
        };
        _trayIcon.DoubleClick += (_, _) => Dispatcher.Invoke(ShowAndRaise);
    }

    private void MainWindow_Closing(object? sender, CancelEventArgs e)
    {
        if (!_allowRealClose)
        {
            e.Cancel = true;
            HideToTray();
        }
    }

    private void MainWindow_Closed(object? sender, EventArgs e)
    {
        _pollTimer.Stop();
        _ipc.WriteUiHeartbeat(false, GetActiveTabName());
        _hotkey?.Dispose();
        if (_trayIcon != null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
            _trayIcon = null;
        }
    }

    private void RaiseWindowTopmost()
    {
        try
        {
            var hwnd = new WindowInteropHelper(this).EnsureHandle();
            if (Topmost)
            {
                Topmost = false;
                Topmost = true;
                SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
            }
        }
        catch
        {
            // Ignore transient Win32 errors
        }
    }

    public void BringToFrontFromExternal() => ShowAndRaise();

    private void ShowAndRaise()
    {
        ShowInTaskbar = true;
        Show();
        WindowState = WindowState.Normal;
        RaiseWindowTopmost();
        Activate();
        SendHeartbeat(true);
        PollLiveState();
    }

    private string GetActiveTabName()
    {
        if (TabResources?.IsChecked == true) return "resources";
        if (TabJobs?.IsChecked == true) return "jobs";
        if (TabCombat?.IsChecked == true) return "combat";
        return "repeatables";
    }

    private void SendHeartbeat(bool visible)
    {
        _lastHeartbeat = DateTime.UtcNow;
        _ipc.WriteUiHeartbeat(visible, GetActiveTabName());
    }

    private void HideToTray()
    {
        Hide();
        ShowInTaskbar = false;
        SendHeartbeat(false);
    }

    private void ToggleOverlay()
    {
        if (Visibility == Visibility.Visible)
        {
            HideToTray();
        }
        else
        {
            ShowAndRaise();
        }
    }

    private void Header_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ButtonState == MouseButtonState.Pressed)
            DragMove();
    }

    private void PinBtn_Click(object sender, RoutedEventArgs e)
    {
        Topmost = !Topmost;
        PinBtn.Content = Topmost ? "Pinned" : "Unpinned";
    }

    private void HideBtn_Click(object sender, RoutedEventArgs e) => HideToTray();
    private void CloseBtn_Click(object sender, RoutedEventArgs e) => HideToTray();

    private void Tab_Checked(object sender, RoutedEventArgs e)
    {
        if (PanelRepeatables == null || PanelResources == null || PanelJobs == null || PanelCombat == null)
            return;

        PanelRepeatables.Visibility = TabRepeatables.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
        PanelResources.Visibility = TabResources.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
        PanelJobs.Visibility = TabJobs.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
        PanelCombat.Visibility = TabCombat.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
        SendHeartbeat(Visibility == Visibility.Visible);
    }

    private void PollLiveState()
    {
        if (Visibility != Visibility.Visible)
            return;

        if ((DateTime.UtcNow - _lastHeartbeat).TotalSeconds >= 2.0)
            SendHeartbeat(true);

        var (state, fresh) = _ipc.ReadState();
        _state = state;

        if (state == null || !fresh)
        {
            StatusDot.Fill = state == null ? BrushOffline : BrushWaiting;
            StatusSubText.Text = state == null
                ? "Waiting for game / UE4SS..."
                : "Paused or signal stale — waiting for live tick...";
            FooterStatsText.Text = "";
            return;
        }

        if (!state.InGlobalMap)
        {
            StatusDot.Fill = BrushWaiting;
            StatusSubText.Text = "Connected (not in Global Campaign map)";
            FooterStatsText.Text = "";
            return;
        }

        StatusDot.Fill = BrushConnected;
        string faction = string.IsNullOrWhiteSpace(state.PlayerFaction) ? "Player" : state.PlayerFaction;
        StatusSubText.Text = $"LIVE  •  {faction}  •  Day {Math.Round(state.DaysPassed):0}  •  {state.Cities.Count} towns";

        double totalCash = state.Cities.Sum(c => c.Cargo.GetValueOrDefault("Resource_Dollars", 0));
        FooterStatsText.Text = $"${Math.Round(totalCash):N0}  |  PP {Math.Round(state.PoliticPoints):N0}";

        if (!string.IsNullOrWhiteSpace(state.LastCmdMsg) && state.LastCmdMsg != _lastToast)
        {
            _lastToast = state.LastCmdMsg;
            SetFooter(state.LastCmdMsg);
        }

        // Update Repeatables status lines
        if (state.ActiveResearch != null && !string.IsNullOrWhiteSpace(state.ActiveResearch.Name))
            ResearchStatusText.Text = $"{ItemCatalog.DisplayName(state.ActiveResearch.Name)} — {ItemCatalog.FormatHours(state.ActiveResearch.Hours)}";
        else
            ResearchStatusText.Text = "No active research";

        int activeBuilds = state.Cities.Sum(c => c.Constructions.Count);
        ConstructStatusText.Text = $"{activeBuilds} active build(s)";

        int activeProds = state.Cities.Sum(c => c.Productions.Count);
        ProdStatusText.Text = $"{activeProds} active line(s)";

        if (state.ActiveLaw != null && !string.IsNullOrWhiteSpace(state.ActiveLaw.Name))
            LawStatusText.Text = $"{ItemCatalog.DisplayName(state.ActiveLaw.Name)} — {ItemCatalog.FormatHours(state.ActiveLaw.Hours)}";
        else
            LawStatusText.Text = "No active law";

        // Update Scope dropdowns when owned cities change
        string sig = string.Join("|", state.Cities.Select(c => c.MapName));
        if (sig != _lastCitiesSignature)
        {
            _lastCitiesSignature = sig;
            RefreshCityDropdowns(state);
        }

        // Refresh active tabs
        if (PanelResources.Visibility == Visibility.Visible)
            RefreshResourceList(state);
        if (PanelJobs.Visibility == Visibility.Visible)
            RefreshJobsList(state);
    }

    private void RefreshCityDropdowns(LiveState state)
    {
        _suppressUiEvents = true;
        string? prevRes = ResScopeBox.SelectedValue as string;
        var resScopes = new List<ScopeOption>
        {
            new("Capital City ★", "__capital__"),
            new("All (Distribute)", "__all_dist__"),
            new("Each Owned City", "__each__"),
        };
        var cityScopes = new List<ScopeOption> { new("All Owned Cities", "") };
        foreach (var c in state.Cities)
        {
            string label = c.IsCapital ? $"{c.DisplayName} ★" : c.DisplayName;
            resScopes.Add(new(label, c.MapName));
            cityScopes.Add(new(label, c.MapName));
        }
        ResScopeBox.ItemsSource = resScopes;
        ResScopeBox.SelectedValue = resScopes.Any(s => s.CityMap == prevRes) ? prevRes : "__capital__";

        string? prevCity = CityScopeBox.SelectedValue as string;
        CityScopeBox.ItemsSource = cityScopes;
        CityScopeBox.SelectedValue = cityScopes.Any(s => s.CityMap == prevCity) ? prevCity : "";
        _suppressUiEvents = false;
    }

    private void RefreshResourceList(LiveState state)
    {
        var allIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var id in state.Catalog) allIds.Add(id);
        foreach (var c in state.Cities)
            foreach (var id in c.Cargo.Keys)
                allIds.Add(id);

        // Update categories once
        var cats = allIds.Select(ItemCatalog.CategoryName).Distinct().OrderBy(s => s).ToList();
        cats.Insert(0, "All Categories");
        if (ResCategoryBox.Items.Count != cats.Count)
        {
            _suppressUiEvents = true;
            string prevCat = ResCategoryBox.SelectedItem as string ?? "All Categories";
            ResCategoryBox.ItemsSource = cats;
            ResCategoryBox.SelectedItem = cats.Contains(prevCat) ? prevCat : "All Categories";
            _suppressUiEvents = false;
        }

        string search = ResSearchBox.Text.Trim();
        string cat = ResCategoryBox.SelectedItem as string ?? "All Categories";
        string scope = ResScopeBox.SelectedValue as string ?? "__all_dist__";

        CityState? singleCity = scope switch
        {
            "__capital__" => state.Cities.FirstOrDefault(c => c.IsCapital) ?? state.Cities.FirstOrDefault(),
            "__all_dist__" or "__each__" => null,
            _ => state.Cities.FirstOrDefault(c => string.Equals(c.MapName, scope, StringComparison.OrdinalIgnoreCase))
        };

        var rows = new List<ResourceRow>();
        foreach (var id in allIds)
        {
            string name = ItemCatalog.DisplayName(id);
            string category = ItemCatalog.CategoryName(id);
            if (cat != "All Categories" && category != cat) continue;
            if (!string.IsNullOrEmpty(search)
                && !name.Contains(search, StringComparison.OrdinalIgnoreCase)
                && !id.Contains(search, StringComparison.OrdinalIgnoreCase))
                continue;

            double stock = singleCity != null
                ? singleCity.Cargo.GetValueOrDefault(id, 0)
                : state.Cities.Sum(c => c.Cargo.GetValueOrDefault(id, 0));

            rows.Add(new ResourceRow
            {
                Id = id,
                Name = name,
                Category = category,
                Stock = stock,
                Rank = ItemCatalog.Rank(id)
            });
        }

        var ordered = rows
            .OrderBy(r => r.Rank)
            .ThenByDescending(r => r.Stock > 0)
            .ThenBy(r => r.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();

        _suppressUiEvents = true;
        ResourceList.ItemsSource = ordered;
        if (!string.IsNullOrEmpty(_selectedItemId))
        {
            var match = ordered.FirstOrDefault(r => string.Equals(r.Id, _selectedItemId, StringComparison.OrdinalIgnoreCase));
            if (match != null) ResourceList.SelectedItem = match;
        }
        _suppressUiEvents = false;
    }

    private void RefreshJobsList(LiveState state)
    {
        var jobs = new List<ActiveJobRow>();
        if (state.ActiveResearch != null && state.ActiveResearch.Hours > 0)
        {
            jobs.Add(new ActiveJobRow
            {
                Kind = "research",
                KindBadge = "RESEARCH",
                Location = state.PlayerFaction,
                Name = ItemCatalog.DisplayName(state.ActiveResearch.Name),
                Hours = state.ActiveResearch.Hours
            });
        }
        if (state.ActiveLaw != null && state.ActiveLaw.Hours > 0)
        {
            jobs.Add(new ActiveJobRow
            {
                Kind = "law",
                KindBadge = "LAW",
                Location = state.PlayerFaction,
                Name = ItemCatalog.DisplayName(state.ActiveLaw.Name),
                Hours = state.ActiveLaw.Hours
            });
        }
        foreach (var c in state.Cities)
        {
            foreach (var b in c.Constructions)
            {
                jobs.Add(new ActiveJobRow
                {
                    Kind = "construction",
                    KindBadge = "BUILD",
                    Location = c.DisplayName,
                    CityMap = c.MapName,
                    Index = b.Index,
                    Name = ItemCatalog.DisplayName(b.Name),
                    Hours = b.Hours
                });
            }
            foreach (var p in c.Productions)
            {
                jobs.Add(new ActiveJobRow
                {
                    Kind = "production",
                    KindBadge = "PROD",
                    Location = $"{c.DisplayName} ({ItemCatalog.DisplayName(p.Facility)})",
                    CityMap = c.MapName,
                    Index = p.Index,
                    Name = ItemCatalog.DisplayName(p.Item),
                    Hours = p.Hours,
                    EffText = p.Efficiency > 0 ? $"  •  {p.Efficiency:0.#}%" : ""
                });
            }
        }
        JobsCountText.Text = $"{jobs.Count} active job(s)";
        JobsList.ItemsSource = jobs;
    }

    // ---- Toggle Handlers ----
    private void TimerMode_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (_suppressUiEvents) return;
        _toggles.ResearchMode = ResearchModeBox.SelectedValue as string ?? "off";
        _toggles.ConstructMode = ConstructModeBox.SelectedValue as string ?? "off";
        _toggles.ProdMode = ProdModeBox.SelectedValue as string ?? "off";
        _ipc.SaveToggles(_toggles);
        SetFooter($"Timers updated: Research={_toggles.ResearchMode}, Build={_toggles.ConstructMode}, Prod={_toggles.ProdMode}");
    }

    private void Toggle_Changed(object sender, RoutedEventArgs e)
    {
        if (_suppressUiEvents) return;
        _toggles.MaxEfficiency = ChkMaxEfficiency.IsChecked == true;
        _toggles.InstantLaws = ChkInstantLaws.IsChecked == true;
        _toggles.MinPolitic = ChkMinPolitic.IsChecked == true;
        _toggles.MinStability = ChkMinStability.IsChecked == true;
        _toggles.MinAuthority = ChkMinAuthority.IsChecked == true;
        _toggles.MinCash = ChkMinCash.IsChecked == true;
        _toggles.NoFogOfWar = ChkNoFog.IsChecked == true;
        _toggles.GodPlayerDamage = ChkGodPlayer.IsChecked == true;
        _toggles.NoRecoil = ChkNoRecoil.IsChecked == true;
        _toggles.BoostSquadDamage = ChkBoostSquad.IsChecked == true;
        _toggles.WeakEnemies = ChkWeakEnemy.IsChecked == true;
        _toggles.UnlockResearchYear = ChkUnlockResearchYear.IsChecked == true;
        _toggles.UnlockWarLaws = ChkUnlockWarLaws.IsChecked == true;
        _toggles.FastReplenish = ChkFastReplenish.IsChecked == true;
        _ipc.SaveToggles(_toggles);
        SetFooter("Live toggles saved & pushed to game.");
    }

    private void UnlockAllTechsBtn_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "unlock_all_research_player" });
        SetFooter("Unlocking entire research tree for your faction only...");
    }

    // ---- Repeatables & Job Actions ----
    private void FinishAllBtn_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "finish_all_timers" });
        SetFooter("Sending: Finish ALL active timers...");
    }

    private void FinishKindBtn_Click(object sender, RoutedEventArgs e)
    {
        string kind = (sender as Button)?.Tag as string ?? "";
        _ipc.SendCommand(new CommandPacket { Action = "finish_all_timers", Kind = kind });
        SetFooter($"Sending: Finish all {kind} timers...");
    }

    private void FinishSingleJob_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.Tag is not ActiveJobRow job) return;
        _ipc.SendCommand(new CommandPacket
        {
            Action = "finish_job",
            Kind = job.Kind,
            CityMap = job.CityMap,
            Index = job.Index
        });
        SetFooter($"Finishing {job.Name}...");
    }

    // ---- Resource Quick Grants ----
    private void QuickAllResEach_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "grant_bulk", Preset = "all_resources", Amount = 100000, Mode = "add_each" });
        SetFooter("Granting +100,000 of all 23 resources to every owned town...");
    }
    private void QuickAllItemsEach_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "grant_bulk", Preset = "all_items", Amount = 100000, Mode = "add_each" });
        SetFooter("Granting +100,000 of all catalog items to every owned town...");
    }
    private void QuickCash_Click(object sender, RoutedEventArgs e)
        => SendCargo("Resource_Dollars", 50000, "add_national", "");
    private void QuickReservists_Click(object sender, RoutedEventArgs e)
        => SendCargo("Reservists", 500, "add_national", "");
    private void QuickPolitic_Click(object sender, RoutedEventArgs e)
        => _ipc.SendCommand(new CommandPacket { Action = "add_points", Stat = "politic", Amount = 500 });
    private void QuickStability_Click(object sender, RoutedEventArgs e)
        => _ipc.SendCommand(new CommandPacket { Action = "add_points", Stat = "stability", Amount = 100 });

    private void ResFilter_Changed(object sender, EventArgs e)
    {
        if (ResSearchPlaceholder != null)
            ResSearchPlaceholder.Visibility = string.IsNullOrEmpty(ResSearchBox.Text) ? Visibility.Visible : Visibility.Collapsed;
        if (_suppressUiEvents || _state == null) return;
        RefreshResourceList(_state);
    }

    private void ResourceList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_suppressUiEvents) return;
        if (ResourceList.SelectedItem is ResourceRow row)
        {
            _selectedItemId = row.Id;
            SelectedItemLabel.Text = $"{row.Name} ({row.Stock:N0})";
            SelectedItemIdLabel.Text = row.Id;
        }
    }

    private void ResAdd100_Click(object sender, RoutedEventArgs e) => ApplySelectedCargo(100);
    private void ResAdd1K_Click(object sender, RoutedEventArgs e) => ApplySelectedCargo(1000);
    private void ResAdd10K_Click(object sender, RoutedEventArgs e) => ApplySelectedCargo(10000);

    private void ResApplyCustom_Click(object sender, RoutedEventArgs e)
    {
        if (!double.TryParse(ResAmountBox.Text.Trim(), out double val))
        {
            SetFooter("Enter a valid number.");
            return;
        }
        ApplySelectedCargo(val);
    }

    private (string Mode, string CityMap) ResolveScope()
    {
        string scope = ResScopeBox.SelectedValue as string ?? "__capital__";
        if (scope == "__each__") return ("add_each", "");
        if (scope == "__all_dist__") return ("add_national", "");
        if (scope == "__capital__")
        {
            var cap = _state?.Cities.FirstOrDefault(c => c.IsCapital) ?? _state?.Cities.FirstOrDefault();
            return cap != null ? ("add_city", cap.MapName) : ("add_capital", "");
        }
        return ("add_city", scope);
    }

    private void BestOfBest_Click(object sender, RoutedEventArgs e)
    {
        string pack = BestPackBox.SelectedValue as string ?? "auto";
        string scope = ResScopeBox.SelectedValue as string ?? "__capital__";
        string mode = scope switch
        {
            "__capital__" => "add_capital",
            "__each__" => "add_each",
            "__all_dist__" => "add_national",
            _ => "add_city"
        };
        string city = (mode == "add_city") ? scope : "";
        _ipc.SendCommand(new CommandPacket
        {
            Action = "grant_pack",
            Pack = pack,
            Mode = mode,
            CityMap = city
        });
        SetFooter($"Spawning Best of the Best ({pack})...");
    }

    private void ResAddVisible_Click(object sender, RoutedEventArgs e)
    {
        if (!double.TryParse(ResAmountBox.Text.Trim(), out double val))
        {
            SetFooter("Enter a valid number.");
            return;
        }
        var visible = (ResourceList.ItemsSource as IEnumerable<ResourceRow>)?.Select(r => r.Id).ToList() ?? [];
        if (visible.Count == 0)
        {
            SetFooter("No visible items match the current filter.");
            return;
        }
        var (mode, city) = ResolveScope();
        _ipc.SendCommand(new CommandPacket
        {
            Action = "grant_bulk",
            Items = visible,
            Amount = val,
            Mode = mode,
            CityMap = city
        });
        SetFooter($"Granting {val:+0;-0} to {visible.Count} visible item(s)...");
    }

    private void ApplySelectedCargo(double delta)
    {
        if (string.IsNullOrEmpty(_selectedItemId))
        {
            SetFooter("Select a resource/item from the list first.");
            return;
        }
        var (mode, city) = ResolveScope();
        SendCargo(_selectedItemId, delta, mode, city);
    }

    private void SendCargo(string itemId, double amount, string mode, string cityMap)
    {
        _ipc.SendCommand(new CommandPacket
        {
            Action = "modify_cargo",
            ItemId = itemId,
            Amount = amount,
            Mode = mode,
            CityMap = cityMap
        });
        SetFooter($"Applying {itemId} ({amount:+0;-0})...");
    }

    // ---- Cities, Army, Combat & Console ----
    private void CityBoost_Click(object sender, RoutedEventArgs e)
    {
        string boost = (sender as Button)?.Tag as string ?? "";
        string cityMap = CityScopeBox.SelectedValue as string ?? "";
        double amt = boost == "add_population" ? 1000 : 500;
        _ipc.SendCommand(new CommandPacket
        {
            Action = "city_boost",
            Boost = boost,
            CityMap = cityMap,
            Amount = amt
        });
        SetFooter($"Sending city boost: {boost}...");
    }

    private void ReplenishArmies_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "replenish_armies" });
        SetFooter("Replenishing player armies & garrisons...");
    }

    private void ResupplyBtn_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "resupply_armies" });
        SetFooter("Calling army resupply...");
    }

    private void ToggleConsole_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "toggle_console" });
        SetFooter("Toggling in-game console...");
    }

    private void RunConsoleCmd_Click(object sender, RoutedEventArgs e)
    {
        string text = ConsoleCmdBox.Text.Trim();
        if (string.IsNullOrEmpty(text)) return;
        _ipc.SendCommand(new CommandPacket { Action = "run_console_cmd", Text = text });
        SetFooter($"Sent console command: {text}");
    }

    private void RefreshDiag_Click(object sender, RoutedEventArgs e)
    {
        _ipc.SendCommand(new CommandPacket { Action = "refresh_diagnostics" });
        SetFooter("Refreshing ipc/diagnostics.txt...");
    }

    private void SetFooter(string msg) => FooterStatusText.Text = msg;
}
