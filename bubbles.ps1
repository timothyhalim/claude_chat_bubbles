# Floating bubbles for Claude Code sessions. Run with -Test for the self-check.
param([switch]$Test)
$ErrorActionPreference = 'Stop'

function Get-BubbleState($s) {
    if ($s.status -eq 'waiting') { return 'needs' }
    # A session with a background task reports busy even when its turn is over and it waits for the user.
    if ($s.status -eq 'busy' -and $s.turn -notin 'asks', 'done') { return 'working' }
    if ($s.turn -eq 'new') { return 'idle' }   # Claude calls a new or resumed chat blocked, but it asks nothing
    if ($s.turn -eq 'asks') { return 'needs' }
    if ($s.state -in 'blocked', 'failed') { return 'needs' }
    # After a restart, state can stay "working" on a session that does nothing; the live status wins.
    if ($s.state -eq 'working' -and $s.status -notin 'idle', 'busy') { return 'working' }
    'idle'
}
# The full list also holds old finished sessions: show those only if they were live while this app ran.
function Test-Shown($s, $seen) {
    if ($s.pid -or $s.kind -eq 'interactive' -or $s.state -in 'working', 'blocked') { return $true }
    $seen -and $s.state -ne 'stopped'
}
# Who is up, from the last transcript lines: "asks" or "done" when the turn is over, nothing while it runs.
# ponytail: a question is a "?" in the last paragraph, and the transcript format is internal to Claude Code; a Stop hook would be the supported way
function Get-Turn($lines) {
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($lines[$i] -notmatch '"type":\s*"(user|assistant)"') { continue }
        try { $e = $lines[$i] | ConvertFrom-Json } catch { return }
        if ($e.type -notin 'user', 'assistant' -or $e.isSidechain) { continue }
        if ($e.type -eq 'user' -or $e.message.stop_reason -ne 'end_turn') { return }
        $text = (@($e.message.content) | Where-Object type -eq 'text' | ForEach-Object { $_.text }) -join "`n`n"
        if (($text.Trim() -split '\n\s*\n')[-1].Contains('?')) { return 'asks' }
        return 'done'
    }
}
# Busy with the turn over means a shell or subagent still runs, and closing would stop it.
function Test-Finished($s) { $s.kind -eq 'background' -and $s.status -ne 'busy' -and (Get-BubbleState $s) -eq 'idle' }
function Get-Alert($old, $new) {
    if ($new -eq 'needs' -and $old -ne 'needs') { return 'needs' }
    if ($new -eq 'idle' -and $old -eq 'working') { return 'done' }
}
# At start, sessions already asking count as unread; finished ones do not.
function Test-Unread($was, $state, $alert, $looking, $first) {
    if ($looking -or $state -eq 'working') { return $false }
    [bool]($was -or $alert -or ($first -and $state -eq 'needs'))
}
function Get-Initials($name) {
    $w = @([regex]::Matches($name, '[\p{L}\p{N}]+') | Select-Object -First 2 | ForEach-Object { $_.Value.Substring(0, 1).ToUpper() })
    if ($w) { -join $w } else { '?' }
}
# Left and top of the strip when locked to a corner of the work area.
function Get-CornerPosition($corner, $area, $w, $h) {
    $gap = 8
    if ($corner -like '*left') { $area.Left + $gap } else { $area.Right - $w - $gap }
    if ($corner -like 'Top*') { $area.Top + $gap } else { $area.Bottom - $h - $gap }
}

if ($Test) {
    $area = @{ Left = 0; Top = 0; Right = 1000; Bottom = 800 }
    $cases = @(
        @((Get-BubbleState @{status = 'waiting'; state = 'blocked' }), 'needs'),
        @((Get-BubbleState @{status = 'busy'; state = 'blocked' }), 'working'),
        @((Get-BubbleState @{state = 'blocked' }), 'needs'),
        @((Get-BubbleState @{status = 'idle' }), 'idle'),
        @((Get-BubbleState @{status = 'busy'; state = 'working'; turn = 'asks' }), 'needs'),
        @((Get-BubbleState @{status = 'busy'; state = 'working'; turn = 'done' }), 'idle'),
        @((Test-Finished @{kind = 'background'; status = 'busy'; turn = 'done' }), $false),
        @((Get-Turn @('{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Built.\n\nMerge it?"}]}}', '{"type":"system"}')), 'asks'),
        @((Get-Turn @('{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Why? Because.\n\nAll done."}]}}')), 'done'),
        @((Get-Turn @('{"type":"assistant","message":{"stop_reason":"tool_use","content":[]}}')), $null),
        @((Get-BubbleState @{status = 'idle'; state = 'blocked'; turn = 'new' }), 'idle'),
        @((Get-BubbleState @{status = 'busy'; state = 'working'; turn = 'new' }), 'working'),
        @((Get-Turn @('{"type":"assistant","message":{"stop_reason":"end_turn","content":[]}}', '{"type":"user","message":{"content":"go"}}')), $null),
        @((Get-BubbleState @{status = 'idle'; state = 'working' }), 'idle'),
        @((Get-BubbleState @{state = 'working' }), 'working'),
        @((Test-Finished @{kind = 'background'; status = 'idle'; state = 'working' }), $true),
        @((Get-BubbleState @{status = 'idle'; state = 'done' }), 'idle'),
        @((Get-Alert 'working' 'needs'), 'needs'),
        @((Get-Alert $null 'needs'), 'needs'),
        @((Get-Alert 'needs' 'needs'), $null),
        @((Get-Alert 'working' 'idle'), 'done'),
        @((Get-Alert $null 'idle'), $null),
        @((Test-Finished @{kind = 'background'; status = 'idle'; state = 'done' }), $true),
        @((Test-Finished @{kind = 'background'; status = 'busy'; state = 'done' }), $false),
        @((Test-Finished @{kind = 'background'; status = 'idle'; state = 'blocked' }), $false),
        @((Test-Finished @{kind = 'interactive'; status = 'idle' }), $false),
        @((Test-Shown @{state = 'done' } $false), $false),
        @((Test-Shown @{state = 'done' } $true), $true),
        @((Test-Shown @{state = 'done'; pid = 1 } $false), $true),
        @((Test-Shown @{state = 'stopped' } $true), $false),
        @((Test-Shown @{state = 'blocked' } $false), $true),
        @((Test-Unread $false 'needs' 'needs' $false $false), $true),
        @((Test-Unread $true 'needs' $null $false $false), $true),
        @((Test-Unread $true 'idle' $null $true $false), $false),
        @((Test-Unread $false 'idle' $null $false $false), $false),
        @((Test-Unread $true 'working' $null $false $false), $false),
        @((Test-Unread $false 'needs' $null $false $true), $true),
        @(((Get-CornerPosition 'Top left' $area 66 300) -join ','), '8,8'),
        @(((Get-CornerPosition 'Top right' $area 66 300) -join ','), '926,8'),
        @(((Get-CornerPosition 'Bottom left' $area 300 66) -join ','), '8,726'),
        @(((Get-CornerPosition 'Bottom right' $area 300 66) -join ','), '692,726'),
        @((Get-Initials 'hello-world'), 'HW'),
        @((Get-Initials '...'), '?')
    )
    foreach ($c in $cases) { if ($c[0] -ne $c[1]) { throw "expected '$($c[1])', got '$($c[0])'" } }
    "ok: $($cases.Count) checks"; return
}

Add-Type -AssemblyName PresentationFramework, System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -Namespace CB -Name Win -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hgt, uint flags);
[DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
[DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
'@

$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'claude-bubbles', [ref]$created)
if (-not $created) { return }
# When a Claude session starts this app, its session id and tokens must not reach the sessions opened from here.
Get-ChildItem env:CLAUDE* | Where-Object { -not [Environment]::GetEnvironmentVariable($_.Name, 'User') -and -not [Environment]::GetEnvironmentVariable($_.Name, 'Machine') } | Remove-Item

$claude = (Get-Command claude -CommandType Application | Select-Object -First 1).Source
$wtClass = 'CASCADIA_HOSTING_WINDOW_CLASS'
$isTab = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::TabItem)
$script:opening = $null  # id of the tab being added, so a double click does not add two
$script:last = @{}       # sessionId -> state
$script:unread = @{}     # sessionId -> $true when it finished or asked and was not opened since
$script:sessions = @()
$script:order = New-Object 'Collections.Generic.List[string]'
$script:first = $true
$script:drawn = $null
$script:proc = $null
$script:alerted = $null

function Start-Claude($arguments, $dir) {
    $i = New-Object System.Diagnostics.ProcessStartInfo $claude, $arguments
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true
    $i.RedirectStandardOutput = $true
    $i.StandardOutputEncoding = [Text.Encoding]::UTF8
    if ($dir) { $i.WorkingDirectory = $dir }
    [Diagnostics.Process]::Start($i)
}

function Get-Title($h) {
    $sb = New-Object Text.StringBuilder 512
    [void][CB.Win]::GetWindowText($h, $sb, 512)
    $sb.ToString()
}
# All background sessions share one Terminal window, one tab each, titled "name [id]". Finds it even while hidden.
function Get-Pane {
    $h = [IntPtr]::Zero
    while (($h = [CB.Win]::FindWindowEx([IntPtr]::Zero, $h, $wtClass, [NullString]::Value)) -ne [IntPtr]::Zero) {
        if ((Get-Title $h) -match '\[[0-9a-f]{8}\]$') { return $h }
    }
    [IntPtr]::Zero
}
function Select-PaneTab($h, $id) {
    # A window that was hidden lists no tabs until it has redrawn.
    for ($i = 0; $i -lt 20; $i++) {
        $tabs = [Windows.Automation.AutomationElement]::FromHandle($h).FindAll('Descendants', $isTab)
        if ($tabs.Count) { break }
        Start-Sleep -Milliseconds 25
    }
    foreach ($tab in $tabs) {
        if (-not $tab.Current.Name.EndsWith("[$id]")) { continue }
        $tab.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
        return $true
    }
    $false
}
function Set-PanePosition($h) {
    $r = New-Object CB.Win+RECT
    [void][CB.Win]::GetWindowRect($script:hwnd, [ref]$r)
    $a = [Windows.Forms.Screen]::FromHandle($script:hwnd).WorkingArea
    $w = [int][Math]::Min(900, $a.Width * 0.6); $ht = [int]($a.Height * 0.8)
    $x = if ($r.L - $w -ge $a.Left) { $r.L - $w } else { $r.R }
    $y = [Math]::Max($a.Top, [Math]::Min($r.T, $a.Bottom - $ht))
    if ($script:direction -eq 'Horizontal') {
        # Beside a wide strip there is no room, so go below or above it, whichever has more.
        $above = $r.T - $a.Top; $below = $a.Bottom - $r.B
        $ht = [Math]::Min($ht, [Math]::Max($above, $below))
        $x = [Math]::Max($a.Left, [Math]::Min($r.L, $a.Right - $w))
        $y = if ($below -ge $above) { $r.B } else { $r.T - $ht }
    }
    [void][CB.Win]::SetWindowPos($h, [IntPtr]::Zero, $x, $y, $w, $ht, 0x44)
    [void][CB.Win]::SetForegroundWindow($h)
}

function Open-Pane($id, $name) {
    if ($id -notmatch '^[0-9a-f]{8}$' -or $script:opening -eq $id) { return }
    $h = Get-Pane
    if ($h -ne [IntPtr]::Zero) {
        $visible = [CB.Win]::IsWindowVisible($h)
        if ($visible -and $h -eq [CB.Win]::GetForegroundWindow() -and (Get-Title $h).EndsWith("[$id]")) {
            [void][CB.Win]::ShowWindow($h, 0); return
        }
        if (-not $visible -or [CB.Win]::IsIconic($h)) { [void][CB.Win]::ShowWindow($h, 9); Set-PanePosition $h }
        if (Select-PaneTab $h $id) { [void][CB.Win]::SetForegroundWindow($h); return }
    }
    $title = "$($name -replace '[";\\]', '') [$id]"   # ; splits wt commands
    Start-Process wt.exe "-w claude-bubbles new-tab --title `"$title`" --suppressApplicationTitle `"$claude`" attach $id"
    $script:opening = $id
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(100)
    $t.Tag = @{ id = $id; tries = 0; isNew = $h -eq [IntPtr]::Zero }
    $t.Add_Tick({
        param($timer)
        $h = Get-Pane
        $ready = $h -ne [IntPtr]::Zero -and (Get-Title $h).EndsWith("[$($timer.Tag.id)]")
        if (-not $ready -and ++$timer.Tag.tries -le 100) { return }
        $timer.Stop()
        $script:opening = $null
        if ($ready) { if ($timer.Tag.isNew) { Set-PanePosition $h } else { [void][CB.Win]::SetForegroundWindow($h) } }
    })
    $t.Start()
}
# ponytail: tabs are matched by name, so two tabs with one name open the first; needs a pid-to-tab map to fix
function Open-Tab($name) {
    $ae = [Windows.Automation.AutomationElement]
    $isWt = New-Object Windows.Automation.PropertyCondition($ae::ClassNameProperty, $wtClass)
    foreach ($w in $ae::RootElement.FindAll('Children', $isWt)) {
        foreach ($tab in $w.FindAll('Descendants', $isTab)) {
            if ($tab.Current.Name -ne $name -and -not $tab.Current.Name.EndsWith(" $name")) { continue }
            $tab.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
            $h = [IntPtr]$w.Current.NativeWindowHandle
            if ([CB.Win]::IsIconic($h)) { [void][CB.Win]::ShowWindow($h, 9) }
            [void][CB.Win]::SetForegroundWindow($h)
            return
        }
    }
    $tray.ShowBalloonTip(5000, $name, 'No Terminal tab with this name was found.', 'Warning')
}

function Open-Session($s) {
    $script:unread.Remove($s.sessionId)
    try { if ($s.kind -eq 'background') { Open-Pane $s.id $s.name } else { Open-Tab $s.name } }
    catch { $tray.ShowBalloonTip(5000, 'Could not open session', $_.Exception.Message, 'Error') }
    Update-Bubbles
}

$script:closing = @{}    # sessionId -> $true while a session is being closed, so its bubble stays hidden
function Close-Session($s) {
    $script:closing[$s.sessionId] = $true
    Update-Bubbles
    # Runs after the bubble is gone from the screen. ponytail: blocks the strip for about a second, make it async if that annoys
    [void]$window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action[object]] {
        param($job)
        $problem = try { Stop-Session $job.id } catch { $_.Exception.Message }
        if ($problem) {
            $script:closing.Remove($job.id)
            Update-Bubbles
            $tray.ShowBalloonTip(8000, $job.name, "Not closed: $problem", 'Warning')
        }
    }, @{ id = $s.sessionId; name = $s.name })
}

# Returns what went wrong, or nothing.
function Stop-Session($sessionId) {
    # Ask again: the bubble can be seconds old and the session may be working by now.
    $p = Start-Claude 'agents --json --all'
    $now = $p.StandardOutput.ReadToEnd() | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object sessionId -eq $sessionId
    if (-not $now) { return }
    Add-Turn $now
    if (-not (Test-Finished $now)) { return 'it started working again.' }
    if ($now.pid) { $p = Start-Claude "stop $($now.id)"; [void]$p.StandardOutput.ReadToEnd(); $p.WaitForExit() }
    $p = Start-Claude "rm $($now.id)"; [void]$p.StandardOutput.ReadToEnd(); $p.WaitForExit()
    if ($p.ExitCode) { return "run 'claude rm $($now.id)' in a terminal to see why." }
}

function New-Session {
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'Folder for the new Claude session'
    if ($script:folder) { $d.SelectedPath = $script:folder }
    if ($d.ShowDialog() -ne 'OK') { return }
    $script:folder = $d.SelectedPath
    $p = Start-Claude '--bg' $d.SelectedPath
    $out = $p.StandardOutput.ReadToEnd()
    if ($out -match 'claude attach ([0-9a-f]+)') { Open-Pane $Matches[1] 'New session' }
    else { [void][Windows.MessageBox]::Show("Claude did not start a session in $($d.SelectedPath).`n`nIf this folder is new, run 'claude' there once and accept the trust prompt.`n`n$out", 'Claude bubbles') }
}

function New-Bubble($text, $fill, $label, $state, $tag, $isUnread) {
    [xml]$x = @'
<Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Width="60" Height="60" Margin="3" Cursor="Hand">
  <Ellipse x:Name="Fill" Margin="5"/>
  <Ellipse x:Name="Ring" StrokeThickness="3" Stroke="Transparent" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><RotateTransform/></Ellipse.RenderTransform></Ellipse>
  <TextBlock x:Name="Text" Foreground="White" FontSize="18" FontWeight="SemiBold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
  <Border x:Name="Badge" Width="20" Height="20" CornerRadius="10" HorizontalAlignment="Right" VerticalAlignment="Top" Visibility="Collapsed">
    <TextBlock x:Name="BadgeText" Foreground="White" FontSize="12" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
  </Border>
</Grid>
'@
    $g = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x))
    $g.FindName('Fill').Fill = $fill
    $g.FindName('Text').Text = $text
    $g.ToolTip = $label
    $g.Tag = $tag
    $ring = $g.FindName('Ring'); $badge = $g.FindName('Badge')
    if ($state -eq 'working') {
        $ring.Stroke = '#F2B84B'
        $ring.StrokeDashArray = '10,4'
        $spin = New-Object Windows.Media.Animation.DoubleAnimation 0, 360, ([TimeSpan]::FromSeconds(3))
        $spin.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
        $ring.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $spin)
    }
    elseif ($state) {
        # The badge shows the state; the outline means it has not been read yet.
        $color, $mark = if ($state -eq 'needs') { '#E5484D', '!' } else { '#2E9E5B', [string][char]0x2713 }
        $badge.Background = $color; $badge.Visibility = 'Visible'
        $g.FindName('BadgeText').Text = $mark
        if ($isUnread) { $ring.Stroke = $color }
    }
    if ($tag -and (Test-Finished $tag)) {
        # Hovering a finished bubble turns its corner into a grey close button, red once the pointer is on it.
        $badge.Tag = @{ session = $tag; color = $badge.Background }
        $badge.ToolTip = 'Close session'
        $paint = {
            param($el)   # the bubble or its badge
            $b = $el.FindName('Badge')
            $b.Background = if ($b.IsMouseOver) { '#E5484D' } elseif ($b.Parent.IsMouseOver) { '#6B7280' } else { $b.Tag.color }
            $el.FindName('BadgeText').Text = [string][char]$(if ($b.Parent.IsMouseOver) { 0x00D7 } else { 0x2713 })
        }
        foreach ($el in $g, $badge) { $el.Add_MouseEnter($paint); $el.Add_MouseLeave($paint) }
        $badge.Add_MouseLeftButtonDown({
            param($b, $e)
            $e.Handled = $true   # or the bubble underneath would open the chat
            try { Close-Session $b.Tag.session } catch { $tray.ShowBalloonTip(5000, 'Could not close session', $_.Exception.Message, 'Error') }
        })
    }
    $g.Add_MouseLeftButtonDown({
        param($bubble)
        if ($script:corner -eq 'Off') {
            $x0 = $window.Left; $y0 = $window.Top
            try { $window.DragMove() } catch [InvalidOperationException] { }  # button already released on a fast click
            if ([Math]::Abs($window.Left - $x0) + [Math]::Abs($window.Top - $y0) -gt 4) { return }
        }
        if ($bubble.Tag) { Open-Session $bubble.Tag } else { New-Session }
    })
    if (-not $tag) { $g.Add_MouseRightButtonUp({ Open-Menu }) }
    [void]$panel.Children.Add($g)
}

$colors = '#3B6FB6', '#7A4FA3', '#2F7F79', '#A3543B', '#5B6B2F', '#A03E6B', '#4B5563', '#8A6416'
function Update-Bubbles {
    $rows = @(foreach ($s in $script:sessions) {
        if ($script:closing[$s.sessionId]) { continue }
        [pscustomobject]@{ s = $s; st = $script:last[$s.sessionId]; unread = [bool]$script:unread[$s.sessionId] }
    })
    $sig = ($rows | ForEach-Object { "$($_.s.sessionId)|$($_.s.id)|$($_.s.name)|$($_.st)|$($_.unread)|$(Test-Finished $_.s)" }) -join "`n"
    if ($sig -ceq $script:drawn) { return }
    $script:drawn = $sig
    $panel.Children.Clear()
    # Locked, "+" sits in the corner and sessions grow away from it, oldest nearest.
    $plusFirst = $script:corner -like $(if ($script:direction -eq 'Horizontal') { '*left' } else { 'Top*' })
    if ($plusFirst) { New-Bubble '+' '#374151' "New session`nRight-click for options" $null $null $false }
    elseif ($script:corner -ne 'Off') { [array]::Reverse($rows) }
    foreach ($r in $rows) {
        $say = @{ working = 'working'; needs = 'needs you'; idle = 'finished' }[$r.st]
        if ($r.unread) { $say += ', not read yet' }
        $c = $colors[[Convert]::ToInt32($r.s.sessionId.Substring(0, 2), 16) % $colors.Count]
        New-Bubble (Get-Initials $r.s.name) $c "$($r.s.name)`n$($r.s.cwd)`n$say" $r.st $r.s $r.unread
    }
    if (-not $plusFirst) { New-Bubble '+' '#374151' "New session`nRight-click for options" $null $null $false }
}

function Test-Looking($s) {
    $h = [CB.Win]::GetForegroundWindow()
    if (-not [CB.Win]::IsWindowVisible($h)) { return $false }   # a pane just hidden can still count as in front
    $title = Get-Title $h
    ($s.id -and $title.EndsWith("[$($s.id)]")) -or ($s.name -and $title.EndsWith($s.name))
}

function Show-Alert($s, $kind) {
    # A tab session that ends its turn with a plain question only reports idle, so finishing alerts too.
    $text = if ($kind -eq 'done') { 'Finished. Your turn.' } elseif ($s.waitingFor) { "Needs you: $($s.waitingFor)" } else { 'Needs you' }
    $script:alerted = $s
    $tray.ShowBalloonTip(8000, $s.name, "$text`n$($s.cwd)", 'Info')
}

$script:turns = @{}      # sessionId -> transcript path, last write time and result
function Read-Turn($id) {
    $c = $script:turns[$id]
    if (-not $c) {
        $file = Get-ChildItem "$HOME\.claude\projects\*\$id.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $file) { return }
        $c = $script:turns[$id] = @{ path = $file.FullName; time = $null; turn = $null }
    }
    $time = [IO.File]::GetLastWriteTimeUtc($c.path)
    if ($time -ne $c.time) {
        $fs = [IO.File]::Open($c.path, 'Open', 'Read', 'ReadWrite, Delete')
        try {
            [void]$fs.Seek(-[Math]::Min($fs.Length, 256KB), 'End')
            $c.turn = Get-Turn @((New-Object IO.StreamReader $fs).ReadToEnd() -split "`n")
        }
        finally { $fs.Dispose() }
        $c.time = $time
    }
    $c.turn
}

function Add-Turn($s) {
    $turn = try {
        if ($s.status -eq 'busy' -or $s.kind -eq 'interactive') { Read-Turn $s.sessionId }
        # ponytail: internal file; if it changes, new and resumed chats show "!" again
        elseif ($s.state -eq 'blocked' -and (Get-Content -Raw "$HOME\.claude\jobs\$($s.id)\state.json" | ConvertFrom-Json).needs -eq 'send a prompt to start') { 'new' }
    } catch { $null }
    $s | Add-Member turn $turn -Force
}

function Read-Sessions($json) {
    # ConvertFrom-Json emits an array as one object in 5.1, hence the second pipe.
    $list = @($json | ConvertFrom-Json | ForEach-Object { $_ })
    # Once a closed session is off the list, stop hiding it, so resuming it brings its bubble back.
    foreach ($id in @($script:closing.Keys)) { if ($list.sessionId -notcontains $id) { $script:closing.Remove($id) } }
    # Opening a background session resets its startedAt, so keep first-seen order or bubbles jump around.
    $list = @($list | Where-Object { $_.sessionId -and (Test-Shown $_ $script:order.Contains($_.sessionId)) } | Sort-Object startedAt)
    foreach ($s in $list) { if (-not $script:order.Contains($s.sessionId)) { $script:order.Add($s.sessionId) } }
    $script:sessions = @($list | Sort-Object { $script:order.IndexOf($_.sessionId) })
    foreach ($s in $script:sessions) {
        if (-not $s.name) { $s | Add-Member name (Split-Path $s.cwd -Leaf) -Force }
        Add-Turn $s
        $new = Get-BubbleState $s
        $alert = if (-not $script:first) { Get-Alert $script:last[$s.sessionId] $new }
        $script:last[$s.sessionId] = $new
        $looking = Test-Looking $s
        $script:unread[$s.sessionId] = Test-Unread $script:unread[$s.sessionId] $new $alert $looking $script:first
        if ($alert -and -not $looking) { Show-Alert $s $alert }
    }
    $script:first = $false
    Update-Bubbles
}

$window = New-Object Windows.Window -Property @{
    Title = 'Claude bubbles'; WindowStyle = 'None'; AllowsTransparency = $true; Background = 'Transparent'
    Topmost = $true; ShowInTaskbar = $false; ShowActivated = $false; SizeToContent = 'WidthAndHeight'; ResizeMode = 'NoResize'
}
$panel = New-Object Windows.Controls.StackPanel
$window.Content = $panel
$window.Left = [Windows.SystemParameters]::WorkArea.Right - 76
$window.Top = [Windows.SystemParameters]::WorkArea.Top + 80

$corners = 'Off', 'Top left', 'Top right', 'Bottom left', 'Bottom right'
$directions = 'Vertical', 'Horizontal'
$settingsFile = "$env:LOCALAPPDATA\claude-bubbles.txt"   # corner|direction
$script:corner, $script:direction = "$(Get-Content $settingsFile -ErrorAction SilentlyContinue)" -split '\|'
if ($script:corner -notin $corners) { $script:corner = 'Off' }
if ($script:direction -notin $directions) { $script:direction = 'Vertical' }
# ponytail: corners are those of the main screen, add a screen choice if someone wants another
function Set-Place {
    if ($script:corner -ne 'Off') {
        $window.Left, $window.Top = Get-CornerPosition $script:corner ([Windows.SystemParameters]::WorkArea) $window.ActualWidth $window.ActualHeight
        return
    }
    # Unlocked, only keep a growing strip on the screens.
    $sp = [Windows.SystemParameters]
    $window.Left = [Math]::Max($sp::VirtualScreenLeft, [Math]::Min($window.Left, $sp::VirtualScreenLeft + $sp::VirtualScreenWidth - $window.ActualWidth))
    $window.Top = [Math]::Max($sp::VirtualScreenTop, [Math]::Min($window.Top, $sp::VirtualScreenTop + $sp::VirtualScreenHeight - $window.ActualHeight))
}
$panel.Orientation = $script:direction
$window.Add_SizeChanged({ Set-Place })
$window.Add_SourceInitialized({
    $script:hwnd = (New-Object Windows.Interop.WindowInteropHelper $window).Handle
    # NOACTIVATE + TOOLWINDOW: clicking a bubble must not steal focus, or the pane toggle cannot tell what was in front
    [void][CB.Win]::SetWindowLong($script:hwnd, -20, ([CB.Win]::GetWindowLong($script:hwnd, -20) -bor 0x08000080))
})

# One menu for the "+" bubble and the tray icon.
[xml]$menuXaml = @'
<ContextMenu xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Placement="MousePoint" Foreground="White" FontSize="13" MinWidth="170">
  <ContextMenu.Template><ControlTemplate TargetType="ContextMenu">
    <Border Background="#374151" CornerRadius="14" Padding="6"><StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Cycle"/></Border>
  </ControlTemplate></ContextMenu.Template>
  <ContextMenu.Resources><Style TargetType="MenuItem">
    <Setter Property="Foreground" Value="White"/>
    <Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
      <Border x:Name="Row" Background="Transparent" CornerRadius="9" Padding="10,5"><DockPanel>
        <Border x:Name="Tick" DockPanel.Dock="Right" Width="16" Height="16" CornerRadius="8" Background="#2E9E5B" Visibility="Hidden">
          <TextBlock Text="&#x2713;" FontSize="10" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ContentPresenter ContentSource="Header" VerticalAlignment="Center"/>
      </DockPanel></Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Row" Property="Background" Value="#5B6678"/></Trigger>
        <Trigger Property="IsChecked" Value="True"><Setter TargetName="Tick" Property="Visibility" Value="Visible"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Foreground" Value="#C3C9D3"/><Setter Property="FontSize" Value="11"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="{x:Static MenuItem.SeparatorStyleKey}" TargetType="Separator"><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Separator"><Border Height="1" Margin="10,5" Background="#5B6678"/></ControlTemplate></Setter.Value></Setter></Style>
  </ContextMenu.Resources>
</ContextMenu>
'@
$menu = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $menuXaml))
function Add-MenuItem($text, $onClick) {
    $item = New-Object Windows.Controls.MenuItem -Property @{ Header = $text; IsEnabled = [bool]$onClick }
    if ($onClick) { $item.Add_Click($onClick) }
    [void]$menu.Items.Add($item)
}
$pick = {
    param($item)
    if ($item.Header -in $corners) { $script:corner = $item.Header } else { $script:direction = $item.Header }
    $panel.Orientation = $script:direction
    $script:drawn = $null; Update-Bubbles   # the order depends on the corner
    Set-Place
    try { Set-Content $settingsFile "$($script:corner)|$($script:direction)" } catch { $tray.ShowBalloonTip(5000, 'Could not save the position', $_.Exception.Message, 'Error') }
}
Add-MenuItem 'Lock position'
foreach ($c in $corners) { Add-MenuItem $c $pick }
Add-MenuItem 'Direction'
foreach ($d in $directions) { Add-MenuItem $d $pick }
[void]$menu.Items.Add((New-Object Windows.Controls.Separator))
Add-MenuItem 'Quit (sessions keep running)' { $window.Close() }
function Open-Menu {
    foreach ($i in $menu.Items) { if ($i -is [Windows.Controls.MenuItem]) { $i.IsChecked = $i.Header -in $script:corner, $script:direction } }
    # The menu only closes on a click elsewhere if this app is in front, so take the front and give it back after.
    $script:front = [CB.Win]::GetForegroundWindow()
    [void][CB.Win]::SetForegroundWindow($script:hwnd)
    $menu.PlacementTarget = $window
    $menu.IsOpen = $true
}
$menu.Add_Closed({ if ([CB.Win]::GetForegroundWindow() -eq $script:hwnd) { [void][CB.Win]::SetForegroundWindow($script:front) } })

$tray = New-Object Windows.Forms.NotifyIcon
# The Claude Code robot, one string per pixel row; each cell is 2x4 px on a 32x32 icon.
$robot = '..XXXXXXXXXXXX..', '..XX.XXXXXX.XX..', 'XXXXXXXXXXXXXXXX', '..XXXXXXXXXXXX..', '...X.X....X.X...'
$bmp = New-Object Drawing.Bitmap 32, 32
$gfx = [Drawing.Graphics]::FromImage($bmp)
$brush = New-Object Drawing.SolidBrush ([Drawing.ColorTranslator]::FromHtml('#D77757'))
for ($y = 0; $y -lt $robot.Count; $y++) {
    for ($x = 0; $x -lt 16; $x++) { if ($robot[$y][$x] -eq 'X') { $gfx.FillRectangle($brush, $x * 2, 6 + $y * 4, 2, 4) } }
}
$tray.Icon = [Drawing.Icon]::FromHandle($bmp.GetHicon())
$tray.Text = 'Claude bubbles'
$tray.Visible = $true
$tray.Add_MouseUp({ param($icon, $e) if ($e.Button -eq 'Right') { Open-Menu } })
$tray.Add_BalloonTipClicked({ if ($script:alerted) { Open-Session $script:alerted } })

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(3)
$poll = {
    if ($script:corner -ne 'Off') { Set-Place }   # follows a moved taskbar or a new resolution
    if ($script:proc) {
        if (-not $script:read.IsCompleted) {
            if (((Get-Date) - $script:proc.StartTime).TotalSeconds -gt 30) { $script:proc.Kill() }
            return
        }
        # A failed poll keeps the previous bubbles.
        try { if ($script:read.Result.Trim()) { Read-Sessions $script:read.Result; $tray.Text = 'Claude bubbles' } } catch { $tray.Text = 'Claude bubbles: last refresh failed' }
        $script:proc.Dispose()
    }
    $script:proc = Start-Claude 'agents --json --all'
    $script:read = $script:proc.StandardOutput.ReadToEndAsync()
}
$timer.Add_Tick($poll)
Update-Bubbles
& $poll
$timer.Start()
try { [void]$window.ShowDialog() }
finally {
    $timer.Stop()
    # Shown first: Terminal asks before closing several tabs, and a hidden window would hide the question.
    $h = Get-Pane
    if ($h -ne [IntPtr]::Zero) { [void][CB.Win]::ShowWindow($h, 9); [void][CB.Win]::PostMessage($h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) }
    $tray.Dispose()
    $mutex.Dispose()
}
