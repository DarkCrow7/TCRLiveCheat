using System.Threading;
using System.Windows;
using System.Windows.Threading;

namespace TCRLiveMenu;

public partial class App : Application
{
    private const string MutexName = @"Local\TCRLiveMenu_SingleInstance_v1";
    private const string ShowEventName = @"Local\TCRLiveMenu_ShowSignal_v1";

    private Mutex? _mutex;
    private EventWaitHandle? _showEvent;
    private CancellationTokenSource? _waitCts;

    protected override void OnStartup(StartupEventArgs e)
    {
        DispatcherUnhandledException += App_DispatcherUnhandledException;
        AppDomain.CurrentDomain.UnhandledException += CurrentDomain_UnhandledException;

        bool createdNew;
        try
        {
            _mutex = new Mutex(true, MutexName, out createdNew);
        }
        catch (AbandonedMutexException)
        {
            createdNew = true;
        }

        if (!createdNew)
        {
            // Another instance is already running — signal it to raise its window and exit cleanly.
            try
            {
                using var existing = EventWaitHandle.OpenExisting(ShowEventName);
                existing.Set();
            }
            catch
            {
                // Ignore if primary hasn't created handle yet
            }
            Shutdown(0);
            return;
        }

        _showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ShowEventName);
        _waitCts = new CancellationTokenSource();
        var token = _waitCts.Token;

        var listener = new Thread(() =>
        {
            while (!token.IsCancellationRequested)
            {
                try
                {
                    if (_showEvent.WaitOne(500))
                    {
                        Dispatcher.BeginInvoke(() =>
                        {
                            if (MainWindow is MainWindow mw)
                                mw.BringToFrontFromExternal();
                        });
                    }
                }
                catch (ObjectDisposedException)
                {
                    break;
                }
                catch
                {
                    // Keep listening
                }
            }
        })
        {
            IsBackground = true,
            Name = "TCRLiveMenu_ShowListener"
        };
        listener.Start();

        base.OnStartup(e);
    }

    private void App_DispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        IpcClient.LogErrorStatic("DispatcherUnhandledException", e.Exception);
        e.Handled = true;
    }

    private void CurrentDomain_UnhandledException(object sender, UnhandledExceptionEventArgs e)
    {
        if (e.ExceptionObject is Exception ex)
            IpcClient.LogErrorStatic("AppDomainUnhandledException", ex);
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _waitCts?.Cancel();
        _showEvent?.Dispose();
        _mutex?.ReleaseMutex();
        _mutex?.Dispose();
        base.OnExit(e);
    }
}
