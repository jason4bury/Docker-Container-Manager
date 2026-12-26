# ---------------------------------------------------------------------------
# Shared look: colours and control styles used by every window
# ---------------------------------------------------------------------------
$script:SharedResources = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
    <SolidColorBrush x:Key="Ink" Color="%%Ink%%"/>
    <SolidColorBrush x:Key="SoftInk" Color="%%SoftInk%%"/>
    <SolidColorBrush x:Key="Page" Color="%%Page%%"/>
    <SolidColorBrush x:Key="Card" Color="%%Card%%"/>
    <SolidColorBrush x:Key="Edge" Color="%%Edge%%"/>
    <SolidColorBrush x:Key="Accent" Color="%%Accent%%"/>
    <SolidColorBrush x:Key="AccentSoft" Color="%%AccentSoft%%"/>
    <SolidColorBrush x:Key="Navy" Color="%%Navy%%"/>
    <SolidColorBrush x:Key="Ok" Color="%%Ok%%"/>
    <SolidColorBrush x:Key="Warn" Color="%%Warn%%"/>
    <SolidColorBrush x:Key="Bad" Color="%%Bad%%"/>
    <SolidColorBrush x:Key="Off" Color="%%Off%%"/>
    <SolidColorBrush x:Key="ScrollThumbFill" Color="%%ScrollThumbFill%%"/>
    <SolidColorBrush x:Key="Orphan" Color="%%Orphan%%"/>
    <SolidColorBrush x:Key="Hover" Color="%%Hover%%"/>
    <SolidColorBrush x:Key="GroupHover" Color="%%GroupHover%%"/>
    <SolidColorBrush x:Key="Selected" Color="%%Selected%%"/>
    <SolidColorBrush x:Key="NoteInk" Color="%%NoteInk%%"/>
    <SolidColorBrush x:Key="BadgeBg" Color="%%BadgeBg%%"/>
    <SolidColorBrush x:Key="BadgeInk" Color="%%BadgeInk%%"/>
    <BooleanToVisibilityConverter x:Key="B2V"/>

    <Style x:Key="Btn" TargetType="Button">
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
        <Setter Property="Background" Value="{StaticResource Card}"/>
        <Setter Property="BorderBrush" Value="{StaticResource Edge}"/>
        <Setter Property="Padding" Value="10,5"/>
        <Setter Property="Margin" Value="0,0,6,0"/>
        <Setter Property="Cursor" Value="Hand"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="Button">
                    <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                            BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
                        <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
                            <TextBlock x:Name="Glyph" Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="13"
                                       VerticalAlignment="Center" Margin="0,0,7,0"/>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                    </Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property="Tag" Value="{x:Null}">
                            <Setter TargetName="Glyph" Property="Visibility" Value="Collapsed"/>
                        </Trigger>
                        <Trigger Property="IsMouseOver" Value="True">
                            <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource Accent}"/>
                        </Trigger>
                        <Trigger Property="IsPressed" Value="True">
                            <Setter TargetName="Bd" Property="Background" Value="{StaticResource AccentSoft}"/>
                        </Trigger>
                        <Trigger Property="IsEnabled" Value="False">
                            <Setter Property="Opacity" Value="0.45"/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
        <Setter Property="Background" Value="{StaticResource Accent}"/>
        <Setter Property="BorderBrush" Value="{StaticResource Accent}"/>
        <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="HeaderBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
        <Setter Property="Margin" Value="0,3,6,3"/>
        <Setter Property="VerticalAlignment" Value="Bottom"/>
        <Setter Property="Background" Value="#22FFFFFF"/>
        <Setter Property="BorderBrush" Value="#44FFFFFF"/>
        <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="LinkBtn" TargetType="Button">
        <Setter Property="Cursor" Value="Hand"/>
        <Setter Property="Foreground" Value="{StaticResource Accent}"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="Button">
                    <TextBlock x:Name="T" Text="{TemplateBinding Content}" Foreground="{TemplateBinding Foreground}"/>
                    <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True">
                            <Setter TargetName="T" Property="TextDecorations" Value="Underline"/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="IconBtn" TargetType="Button">
        <Setter Property="Cursor" Value="Hand"/>
        <Setter Property="Foreground" Value="{StaticResource SoftInk}"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="Button">
                    <Border x:Name="Bd" Background="Transparent" CornerRadius="5" Padding="6,4">
                        <TextBlock Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="13" Foreground="{TemplateBinding Foreground}"/>
                    </Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True">
                            <Setter TargetName="Bd" Property="Background" Value="{StaticResource AccentSoft}"/>
                            <Setter Property="Foreground" Value="{StaticResource Accent}"/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="Field" TargetType="TextBox">
        <Setter Property="Padding" Value="6,4"/>
        <Setter Property="BorderBrush" Value="{StaticResource Edge}"/>
        <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Dot" TargetType="Ellipse">
        <Setter Property="Width" Value="10"/>
        <Setter Property="Height" Value="10"/>
        <Setter Property="Fill" Value="{StaticResource Off}"/>
        <Style.Triggers>
            <DataTrigger Binding="{Binding StateKey}" Value="ok"><Setter Property="Fill" Value="{StaticResource Ok}"/></DataTrigger>
            <DataTrigger Binding="{Binding StateKey}" Value="warn"><Setter Property="Fill" Value="{StaticResource Warn}"/></DataTrigger>
            <DataTrigger Binding="{Binding StateKey}" Value="bad"><Setter Property="Fill" Value="{StaticResource Bad}"/></DataTrigger>
            <DataTrigger Binding="{Binding StateKey}" Value="none">
                <Setter Property="Fill" Value="Transparent"/>
                <Setter Property="Stroke" Value="{StaticResource Off}"/>
                <Setter Property="StrokeThickness" Value="1.5"/>
            </DataTrigger>
        </Style.Triggers>
    </Style>
</ResourceDictionary>
'@

# The shared styles are pasted into each window's <Window.Resources> (where the
# window's XAML has <!--SHARED-->), so StaticResource lookups work at load time.
$script:SharedInner = [regex]::Match($script:SharedResources, '(?s)<ResourceDictionary[^>]*>(.*)</ResourceDictionary>').Groups[1].Value

# Dark mode only: Windows' own control looks are drawn for light backgrounds, so
# text boxes, drop-down lists, menus and scroll bars get dark versions here.
$script:DarkStyles = @'
    <SolidColorBrush x:Key="{x:Static SystemColors.ControlTextBrushKey}" Color="%%Ink%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.WindowTextBrushKey}" Color="%%Ink%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.WindowBrushKey}" Color="%%Card%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.ControlBrushKey}" Color="%%Card%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.GrayTextBrushKey}" Color="%%SoftInk%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.HighlightBrushKey}" Color="%%Selected%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.HighlightTextBrushKey}" Color="%%Ink%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.MenuBrushKey}" Color="%%Card%%"/>
    <SolidColorBrush x:Key="{x:Static SystemColors.MenuTextBrushKey}" Color="%%Ink%%"/>
    <Style TargetType="TextBox">
        <Setter Property="Background" Value="{StaticResource Card}"/>
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
        <Setter Property="BorderBrush" Value="{StaticResource Edge}"/>
        <Setter Property="CaretBrush" Value="{StaticResource Ink}"/>
    </Style>
    <Style TargetType="PasswordBox">
        <Setter Property="Background" Value="{StaticResource Card}"/>
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
        <Setter Property="CaretBrush" Value="{StaticResource Ink}"/>
    </Style>
    <Style TargetType="CheckBox">
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
    </Style>
    <Style TargetType="DataGridColumnHeader">
        <Setter Property="Background" Value="Transparent"/>
        <Setter Property="Foreground" Value="{StaticResource SoftInk}"/>
        <Setter Property="FontWeight" Value="SemiBold"/>
        <Setter Property="Padding" Value="8,6"/>
        <Setter Property="BorderBrush" Value="{StaticResource Edge}"/>
        <Setter Property="BorderThickness" Value="0,0,0,1"/>
    </Style>
    <Style TargetType="ComboBoxItem">
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="ComboBoxItem">
                    <Border x:Name="Bd" Padding="8,4" Background="Transparent">
                        <ContentPresenter/>
                    </Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property="IsSelected" Value="True">
                            <Setter TargetName="Bd" Property="Background" Value="{StaticResource Selected}"/>
                        </Trigger>
                        <Trigger Property="IsHighlighted" Value="True">
                            <Setter TargetName="Bd" Property="Background" Value="{StaticResource Hover}"/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style TargetType="ComboBox">
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="ComboBox">
                    <Grid>
                        <ToggleButton Focusable="False" ClickMode="Press"
                                      IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                            <ToggleButton.Template>
                                <ControlTemplate TargetType="ToggleButton">
                                    <Border x:Name="B" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="4">
                                        <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" HorizontalAlignment="Right"
                                                   VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{StaticResource SoftInk}"/>
                                    </Border>
                                    <ControlTemplate.Triggers>
                                        <Trigger Property="IsMouseOver" Value="True">
                                            <Setter TargetName="B" Property="BorderBrush" Value="{StaticResource Accent}"/>
                                        </Trigger>
                                    </ControlTemplate.Triggers>
                                </ControlTemplate>
                            </ToggleButton.Template>
                        </ToggleButton>
                        <ContentPresenter IsHitTestVisible="False" Margin="8,4,26,4" VerticalAlignment="Center"
                                          Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
                        <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True" Focusable="False"
                               IsOpen="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                            <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1"
                                    MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"
                                    MaxHeight="{TemplateBinding MaxDropDownHeight}">
                                <ScrollViewer>
                                    <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                                </ScrollViewer>
                            </Border>
                        </Popup>
                    </Grid>
                    <ControlTemplate.Triggers>
                        <Trigger Property="IsEnabled" Value="False">
                            <Setter Property="Opacity" Value="0.5"/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="DarkMenu" TargetType="ContextMenu">
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="ContextMenu">
                    <Border Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}" BorderThickness="1" CornerRadius="6" Padding="3">
                        <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Cycle"/>
                    </Border>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="DarkMenuItem" TargetType="MenuItem">
        <Setter Property="Foreground" Value="{StaticResource Ink}"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="MenuItem">
                    <Border x:Name="Bd" Padding="22,5,28,5" Background="Transparent" CornerRadius="4">
                        <ContentPresenter ContentSource="Header" RecognizesAccessKey="True"/>
                    </Border>
                    <ControlTemplate.Triggers>
                        <Trigger Property="IsHighlighted" Value="True">
                            <Setter TargetName="Bd" Property="Background" Value="{StaticResource Hover}"/>
                        </Trigger>
                        <Trigger Property="IsEnabled" Value="False">
                            <Setter Property="Opacity" Value="0.45"/>
                        </Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="DarkSeparator" TargetType="Separator">
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="Separator">
                    <Border Height="1" Margin="8,3" Background="{StaticResource Edge}"/>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="ScrollPage" TargetType="RepeatButton">
        <Setter Property="Focusable" Value="False"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style x:Key="ScrollThumb" TargetType="Thumb">
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Margin="2" Background="{StaticResource ScrollThumbFill}"/></ControlTemplate>
            </Setter.Value>
        </Setter>
    </Style>
    <Style TargetType="ScrollBar">
        <Setter Property="Width" Value="12"/>
        <Setter Property="MinWidth" Value="12"/>
        <Setter Property="Template">
            <Setter.Value>
                <ControlTemplate TargetType="ScrollBar">
                    <Track x:Name="PART_Track" IsDirectionReversed="True">
                        <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                        <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
                        <Track.Thumb><Thumb Style="{StaticResource ScrollThumb}"/></Track.Thumb>
                    </Track>
                </ControlTemplate>
            </Setter.Value>
        </Setter>
        <Style.Triggers>
            <Trigger Property="Orientation" Value="Horizontal">
                <Setter Property="Width" Value="Auto"/>
                <Setter Property="MinWidth" Value="0"/>
                <Setter Property="Height" Value="12"/>
                <Setter Property="MinHeight" Value="12"/>
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="ScrollBar">
                            <Track x:Name="PART_Track">
                                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
                                <Track.Thumb><Thumb Style="{StaticResource ScrollThumb}"/></Track.Thumb>
                            </Track>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Trigger>
        </Style.Triggers>
    </Style>
'@
if ($script:Theme -eq 'Dark') { $script:SharedInner += $script:DarkStyles }

function New-XamlObject([string]$Xaml) {
    $text = $Xaml.Replace('<!--SHARED-->', $script:SharedInner)
    foreach ($k in $script:Pal.Keys) { $text = $text.Replace("%%$k%%", $script:Pal[$k]) }
    $reader = New-Object System.Xml.XmlNodeReader ([xml]$text)
    $obj = [Windows.Markup.XamlReader]::Load($reader)
    if ($script:Theme -eq 'Dark' -and $obj -is [Windows.Window]) {
        $obj.Add_SourceInitialized({
                param($s)
                try { [Dcm.Native]::DarkTitleBar((New-Object Windows.Interop.WindowInteropHelper($s)).Handle) } catch { Write-Verbose 'No dark title bar.' }
            })
    }
    return $obj
}

# ---------------------------------------------------------------------------
# Message boxes in the app's own look (light or dark), instead of the Windows one. Called as
# $script:MsgBox.InvokeReturnAsIs(owner, text, title, buttons, icon, default), with the same
# arguments and answers as [Windows.MessageBox]::Show; the owner can be left out. The text can be
# selected and copied. If the app's window can't be made, the Windows box is used instead.
# ---------------------------------------------------------------------------
$msgBoxXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="WidthAndHeight" MinWidth="360" MaxWidth="560" ResizeMode="NoResize" WindowStartupLocation="CenterOwner" ShowInTaskbar="False"
        FontFamily="Segoe UI" FontSize="13" Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}">
    <Window.Resources><!--SHARED--></Window.Resources>
    <StackPanel Margin="18,18,18,16">
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="MbGlyph" FontFamily="Segoe MDL2 Assets" FontSize="26" VerticalAlignment="Top" Margin="0,0,14,0"/>
            <TextBox x:Name="MbText" Grid.Column="1" IsReadOnly="True" TextWrapping="Wrap" BorderThickness="0" Background="Transparent"
                     Foreground="{StaticResource Ink}" Padding="0" Margin="0,3,0,0" VerticalAlignment="Center" IsTabStop="False"/>
        </Grid>
        <StackPanel x:Name="MbButtons" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0"/>
    </StackPanel>
</Window>
'@

function Show-AppMessage {
    $a = @($args)
    $owner = $null
    if ($a.Count -and $a[0] -isnot [string]) { $owner = $a[0]; $a = @(if ($a.Count -gt 1) { $a[1..($a.Count - 1)] }) }
    $text = [string]$a[0]
    $title = if ($a.Count -gt 1 -and $a[1]) { [string]$a[1] } else { $script:AppName }
    $buttons = if ($a.Count -gt 2 -and $a[2]) { [string]$a[2] } else { 'OK' }
    $icon = if ($a.Count -gt 3 -and $a[3]) { [string]$a[3] } else { 'None' }
    $default = if ($a.Count -gt 4 -and $a[4]) { [string]$a[4] } else { '' }
    try {
        if (-not $script:Pal) { throw 'No theme yet.' }
        $w = New-XamlObject $msgBoxXaml
        $w.Title = $title
        if ($window -and $window.Icon) { $w.Icon = $window.Icon }
        if ($owner -is [Windows.Window] -and $owner.IsLoaded) { $w.Owner = $owner } else { $w.WindowStartupLocation = 'CenterScreen' }
        $look = switch ($icon) {
            { $_ -in 'Information', 'Asterisk' } { @([char]0xE946, 'Accent') }
            { $_ -in 'Warning', 'Exclamation' } { @([char]0xE7BA, 'Warn') }
            { $_ -in 'Error', 'Hand', 'Stop' } { @([char]0xEA39, 'Bad') }
            'Question' { @([char]0xE9CE, 'Accent') }
            default { $null }
        }
        $glyph = $w.FindName('MbGlyph')
        if ($look) { $glyph.Text = [string]$look[0]; $glyph.Foreground = $w.FindResource($look[1]) } else { $glyph.Visibility = 'Collapsed' }
        $w.FindName('MbText').Text = $text
        $names = @(switch ($buttons) { 'YesNo' { 'Yes', 'No' } 'YesNoCancel' { 'Yes', 'No', 'Cancel' } 'OKCancel' { 'OK', 'Cancel' } default { 'OK' } })
        $cancel = switch ($buttons) { 'YesNo' { 'No' } 'YesNoCancel' { 'Cancel' } 'OKCancel' { 'Cancel' } default { 'OK' } }
        if (-not $default -or $default -notin $names) { $default = $names[0] }
        $w.Tag = $cancel
        $panel = $w.FindName('MbButtons')
        foreach ($n in $names) {
            $b = New-Object Windows.Controls.Button
            $b.Content = $n
            $b.MinWidth = 84
            $b.Margin = '8,0,0,0'
            $b.Style = $w.FindResource($(if ($n -eq $default) { 'PrimaryBtn' } else { 'Btn' }))
            $b.IsDefault = ($n -eq $default)
            $b.IsCancel = ($n -eq $cancel)
            $b.Add_Click({ $win = [Windows.Window]::GetWindow($this); $win.Tag = [string]$this.Content; $win.Close() })
            [void]$panel.Children.Add($b)
        }
        $w.Add_ContentRendered({ foreach ($c in $this.FindName('MbButtons').Children) { if ($c.IsDefault) { [void]$c.Focus() } } })
        [void]$w.ShowDialog()
        return [Windows.MessageBoxResult]([string]$w.Tag)
    } catch {
        Write-Verbose "App message box failed: $($_.Exception.Message)"
        $mbArgs = @($text, $title, [Windows.MessageBoxButton]$buttons, [Windows.MessageBoxImage]$icon)
        if ($default) { $mbArgs += [Windows.MessageBoxResult]$default }
        if ($owner -is [Windows.Window] -and $owner.IsLoaded) { $mbArgs = @($owner) + $mbArgs }
        return [Windows.MessageBox]::Show.Invoke($mbArgs)
    }
}
$script:MsgBox = ${function:Show-AppMessage}

# Dark menus: a ContextMenu doesn't pick up the window's styles by itself.
function Set-MenuTheme($Menu, $Owner) {
    if ($script:Theme -ne 'Dark' -or -not $Menu) { return }
    $Menu.Style = $Owner.FindResource('DarkMenu')
    foreach ($item in $Menu.Items) {
        if ($item -is [Windows.Controls.MenuItem]) { $item.Style = $Owner.FindResource('DarkMenuItem') }
        elseif ($item -is [Windows.Controls.Separator]) { $item.Style = $Owner.FindResource('DarkSeparator') }
    }
}

