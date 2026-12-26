# ---------------------------------------------------------------------------
# Main window
# ---------------------------------------------------------------------------
$mainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Docker Container Manager" Width="1650" Height="1080" MinWidth="900" MinHeight="540"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="13"
        Background="{DynamicResource Page}" Foreground="{DynamicResource Ink}"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
    <Window.Resources><!--SHARED--></Window.Resources>
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*" MinHeight="200"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition x:Name="LogRow" Height="221" MinHeight="0"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Header -->
        <Border Grid.Row="0" Padding="16,12">
            <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                    <GradientStop Color="%%HeadA%%" Offset="0"/>
                    <GradientStop Color="%%HeadB%%" Offset="1"/>
                </LinearGradientBrush>
            </Border.Background>
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Image x:Name="ImgLogo" Width="44" Height="44" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
                <StackPanel x:Name="HeaderTitle" Grid.Column="1" VerticalAlignment="Center" Margin="0,0,16,0">
                    <TextBlock Text="Docker Container Manager" FontSize="20" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                    <TextBlock x:Name="TxtSubtitle" Foreground="#CFE0F5" TextTrimming="CharacterEllipsis" Margin="0,2,0,0" MaxWidth="420" HorizontalAlignment="Left"/>
                    <TextBlock x:Name="TxtProject" Foreground="#CFE0F5" TextTrimming="CharacterEllipsis" MaxWidth="520" HorizontalAlignment="Left"/>
                </StackPanel>
                <!-- The buttons wrap onto a second line when the window is narrow, so the title is never cut off. -->
                <WrapPanel x:Name="HeaderButtons" Grid.Column="2" HorizontalAlignment="Right" VerticalAlignment="Center">
                    <!-- Captions above the two lists say what each one is for. -->
                    <StackPanel Margin="0,0,6,0" VerticalAlignment="Bottom">
                        <TextBlock Text="Containers on" FontSize="11" Foreground="#CFE0F5" Margin="2,0,0,0"/>
                        <ComboBox x:Name="CmbMachine" Width="150" Margin="0,2,0,3" VerticalContentAlignment="Center"
                                  ToolTip="Which machine's Docker to manage. Other machines are reached over SSH."/>
                    </StackPanel>
                    <!-- Send sits next to the file it sends. -->
                    <StackPanel Orientation="Horizontal" Margin="0,0,16,0" VerticalAlignment="Bottom">
                        <StackPanel x:Name="PnlRecent" VerticalAlignment="Bottom">
                            <TextBlock x:Name="TxtRecentCaption" Text="Compose file" FontSize="11" MaxWidth="230" TextTrimming="CharacterEllipsis" Foreground="#CFE0F5" Margin="2,0,0,0"/>
                            <ComboBox x:Name="CmbRecent" Width="230" Margin="0,2,0,3" VerticalContentAlignment="Center"
                                      ToolTip="Switch to another compose file you've used on this PC"/>
                        </StackPanel>
                        <Button x:Name="BtnSend" Content="Send" Tag="&#xE898;" Style="{DynamicResource HeaderBtn}" Visibility="Collapsed" Margin="6,3,0,3"
                                ToolTip="Copy the compose file and this machine's Env_ file (as .env) to the machine"/>
                        <!-- Which file the compose file's variables come from. Click to open it (like the .env button). -->
                        <StackPanel Margin="6,0,0,0" VerticalAlignment="Bottom">
                            <TextBlock Text="Variables from" FontSize="11" Foreground="#CFE0F5" Margin="2,0,0,0"/>
                            <Border x:Name="BdEnvFile" Width="200" Margin="0,2,0,3" Background="{StaticResource Card}" BorderBrush="{StaticResource Edge}"
                                    BorderThickness="1" CornerRadius="4" Cursor="Hand" Height="{Binding ActualHeight, ElementName=CmbRecent}">
                                <TextBlock x:Name="TxtEnvFile" Margin="8,0,8,0" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Foreground="{StaticResource Ink}"/>
                            </Border>
                        </StackPanel>
                    </StackPanel>
                    <Button x:Name="BtnBrowse" Content="Compose file..." Tag="&#xE8E5;" Style="{DynamicResource HeaderBtn}"
                            ToolTip="Choose a docker-compose.yml"/>
                    <Button x:Name="BtnEditCompose" Content="Edit" Tag="&#xE70F;" Style="{DynamicResource HeaderBtn}"
                            ToolTip="Open the compose file in your editor. The list updates when you save."/>
                    <Button x:Name="BtnEditEnv" Content=".env" Tag="&#xE70F;" Style="{DynamicResource HeaderBtn}"
                            ToolTip="Open the .env file next to the compose file"/>
                    <Button x:Name="BtnCheck" Content="Check" Tag="&#xE73E;" Style="{DynamicResource HeaderBtn}"
                            ToolTip="Check the compose file for spacing, ${...} variables, port clashes and other mistakes"/>
                    <Button x:Name="BtnDisk" Content="Disk" Tag="&#xEDA2;" Style="{DynamicResource HeaderBtn}"
                            ToolTip="How much space images, containers and the build cache use, and clean-up"/>
                    <Button x:Name="BtnFolder" Content="Folder" Tag="&#xE8B7;" Style="{DynamicResource HeaderBtn}"
                            ToolTip="Open the compose file's folder"/>
                    <Button x:Name="BtnSettings" Content="Settings" Tag="&#xE713;" Style="{DynamicResource HeaderBtn}"/>
                    <Button x:Name="BtnHelp" Content="Help" Tag="&#xE897;" Style="{DynamicResource HeaderBtn}" ToolTip="How to use the app (F1)"/>
                    <Button x:Name="BtnAbout" Content="About" Tag="&#xE946;" Style="{DynamicResource HeaderBtn}" Margin="0,3,0,3"/>
                </WrapPanel>
            </Grid>
        </Border>

        <!-- Banner: Docker not running, compose errors, missing .env -->
        <Border x:Name="Banner" Grid.Row="1" Padding="16,9" Visibility="Collapsed" Background="%%WarnBg%%" BorderBrush="%%WarnEdge%%" BorderThickness="0,0,0,1">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="BannerGlyph" FontFamily="Segoe MDL2 Assets" Text="&#xE7BA;" FontSize="16" VerticalAlignment="Center" Margin="0,0,10,0"/>
                <TextBlock x:Name="BannerText" Grid.Column="1" TextWrapping="Wrap" VerticalAlignment="Center"/>
                <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0">
                    <Button x:Name="BannerAction" Style="{DynamicResource PrimaryBtn}" Visibility="Collapsed"/>
                    <Button x:Name="BannerRetry" Content="Try again" Tag="&#xE72C;" Style="{DynamicResource Btn}" Margin="0"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- Body -->
        <Grid Grid.Row="2" Margin="12,12,12,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="230" MinWidth="170"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <!-- Groups pane -->
            <Border Background="{DynamicResource Card}" BorderBrush="{DynamicResource Edge}" BorderThickness="1" CornerRadius="8">
                <DockPanel>
                    <TextBlock DockPanel.Dock="Top" Text="Groups" FontWeight="SemiBold" Margin="12,10,12,6" Foreground="{DynamicResource SoftInk}"/>
                    <ListBox x:Name="LstGroups" BorderThickness="0" Background="Transparent" Margin="4,0,4,6"
                             ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                        <ListBox.ItemContainerStyle>
                            <Style TargetType="ListBoxItem">
                                <Setter Property="Padding" Value="8,6"/>
                                <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                                <Setter Property="Template">
                                    <Setter.Value>
                                        <ControlTemplate TargetType="ListBoxItem">
                                            <Border x:Name="Bd" CornerRadius="6" Padding="{TemplateBinding Padding}" Background="Transparent">
                                                <ContentPresenter/>
                                            </Border>
                                            <ControlTemplate.Triggers>
                                                <Trigger Property="IsMouseOver" Value="True">
                                                    <Setter TargetName="Bd" Property="Background" Value="{DynamicResource GroupHover}"/>
                                                </Trigger>
                                                <Trigger Property="IsSelected" Value="True">
                                                    <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentSoft}"/>
                                                </Trigger>
                                            </ControlTemplate.Triggers>
                                        </ControlTemplate>
                                    </Setter.Value>
                                </Setter>
                            </Style>
                        </ListBox.ItemContainerStyle>
                        <ListBox.ItemTemplate>
                            <DataTemplate>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <Border x:Name="Swatch" Width="10" Height="10" CornerRadius="3" Margin="0,0,8,0" VerticalAlignment="Center" Background="{Binding Color}"/>
                                    <TextBlock x:Name="N" Grid.Column="1" Text="{Binding Name}" TextTrimming="CharacterEllipsis"/>
                                    <StackPanel Grid.Column="2" Orientation="Horizontal">
                                        <Ellipse Width="7" Height="7" Fill="{DynamicResource Bad}" Margin="6,0,6,0" VerticalAlignment="Center"
                                                 Visibility="{Binding Problem, Converter={StaticResource B2V}}" ToolTip="Something in this group needs a look"/>
                                        <TextBlock Text="{Binding Counts}" Foreground="{DynamicResource SoftInk}" FontSize="12" VerticalAlignment="Center"/>
                                    </StackPanel>
                                </Grid>
                                <DataTemplate.Triggers>
                                    <DataTrigger Binding="{Binding Special}" Value="True">
                                        <Setter TargetName="N" Property="FontStyle" Value="Italic"/>
                                    </DataTrigger>
                                    <DataTrigger Binding="{Binding Key}" Value="*">
                                        <Setter TargetName="Swatch" Property="Visibility" Value="Collapsed"/>
                                        <Setter TargetName="N" Property="FontWeight" Value="SemiBold"/>
                                        <Setter TargetName="N" Property="FontStyle" Value="Normal"/>
                                    </DataTrigger>
                                </DataTemplate.Triggers>
                            </DataTemplate>
                        </ListBox.ItemTemplate>
                    </ListBox>
                </DockPanel>
            </Border>

            <GridSplitter Grid.Column="1" Width="10" HorizontalAlignment="Center" VerticalAlignment="Stretch" Background="Transparent"/>

            <!-- Containers -->
            <Grid Grid.Column="2">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <!-- Search and selection actions -->
                <Grid Margin="0,0,0,8">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Orientation="Horizontal">
                    <Grid Width="220">
                        <TextBox x:Name="TxtSearch" Style="{DynamicResource Field}" Padding="26,4,6,4" ToolTip="Search by name, image, group or port (Ctrl+F)"/>
                        <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE721;" Foreground="{DynamicResource SoftInk}" Margin="8,0,0,0"
                                   VerticalAlignment="Center" IsHitTestVisible="False"/>
                        <TextBlock x:Name="SearchHint" Text="Search" Foreground="{DynamicResource Off}" Margin="27,0,0,0"
                                   VerticalAlignment="Center" IsHitTestVisible="False"/>
                    </Grid>
                    <Button x:Name="BtnClearSearch" Content="Clear" Style="{DynamicResource Btn}" Margin="6,0,0,0" IsEnabled="False" ToolTip="Empty the search box (Esc)"/>
                    </StackPanel>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" Margin="6,0,0,0">
                        <ComboBox x:Name="CmbState" Width="150" VerticalContentAlignment="Center" ToolTip="Show only containers in this state"/>
                        <Button x:Name="BtnView" Style="{DynamicResource Btn}" Margin="6,0,0,0" ToolTip="Switch between the list and cards (Ctrl+T)"/>
                        <Button x:Name="BtnPortainer" Content="Portainer" Tag="&#xE8A7;" Style="{DynamicResource Btn}" Margin="6,0,0,0"
                                ToolTip="Open Portainer on this machine. Starts it if it's stopped, or offers to install it. Right-click to update it or change its data folder."/>
                    </StackPanel>
                    <WrapPanel Grid.Column="2" HorizontalAlignment="Right" VerticalAlignment="Center">
                        <Button x:Name="BtnStart" Content="Start" Tag="&#xE768;" Style="{DynamicResource Btn}" ToolTip="Start the selected containers (creates them if needed)"/>
                        <Button x:Name="BtnStop" Content="Stop" Tag="&#xE71A;" Style="{DynamicResource Btn}" ToolTip="Stop the selected containers"/>
                        <Button x:Name="BtnRestart" Content="Restart" Tag="&#xE72C;" Style="{DynamicResource Btn}" ToolTip="Restart the selected containers"/>
                        <Button x:Name="BtnUpdate" Content="Update" Tag="&#xE896;" Style="{DynamicResource Btn}"
                                ToolTip="Pull the newest images and recreate the selected containers. Stopped ones stay stopped."/>
                        <Button x:Name="BtnConfigure" Content="Configure" Tag="&#xE713;" Style="{DynamicResource Btn}"
                                ToolTip="Environment variables, API keys and passwords, host folders and a shell for the selected container (Ctrl+E)"/>
                        <Button x:Name="BtnLogs" Content="Logs" Tag="&#xE9F9;" Style="{DynamicResource Btn}" ToolTip="Show the logs of the selected container (Ctrl+L)"/>
                        <Button x:Name="BtnSource" Content="Source" Tag="&#xE71B;" Style="{DynamicResource Btn}" ToolTip="Open the selected container's project page (GitHub, GitLab or Docker Hub)"/>
                        <Button x:Name="BtnOpen" Content="Open" Tag="&#xE774;" Style="{DynamicResource Btn}" ToolTip="Open the selected container's web page (Enter)" Margin="0"/>
                    </WrapPanel>
                </Grid>

                <!-- Group bar -->
                <Border Grid.Row="1" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Edge}" BorderThickness="1" CornerRadius="8"
                        Padding="12,8" Margin="0,0,0,8">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock x:Name="TxtGroupName" FontSize="15" FontWeight="SemiBold"/>
                            <TextBlock x:Name="TxtGroupInfo" Foreground="{DynamicResource SoftInk}" Margin="0,1,0,0" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                        <WrapPanel Grid.Column="1" VerticalAlignment="Center">
                            <Button x:Name="BtnAutoGroup" Content="Group automatically..." Tag="&#xE8FD;" Style="{DynamicResource Btn}" Visibility="Collapsed"
                                    ToolTip="Suggest a group for each container that has none, from its image name. You see the list and can change it before anything is saved."/>
                            <Button x:Name="BtnApply" Tag="&#xE73E;" Style="{DynamicResource PrimaryBtn}" Visibility="Collapsed"
                                    ToolTip="Recreate the containers whose settings changed in the compose file. Stopped ones stay stopped."/>
                            <Button x:Name="BtnGroupStart" Content="Start group" Tag="&#xE768;" Style="{DynamicResource Btn}"/>
                            <Button x:Name="BtnGroupStop" Content="Stop group" Tag="&#xE71A;" Style="{DynamicResource Btn}"/>
                            <Button x:Name="BtnGroupUpdate" Content="Update group" Tag="&#xE896;" Style="{DynamicResource Btn}"/>
                            <Button x:Name="BtnRemoveOrphans" Content="Remove all" Tag="&#xE74D;" Style="{DynamicResource Btn}" Visibility="Collapsed"
                                    ToolTip="Remove these containers. Their data folders are not touched."/>
                            <Button x:Name="BtnCheckUpdates" Content="Check for updates" Tag="&#xE895;" Style="{DynamicResource Btn}"
                                    ToolTip="Ask each image's registry whether a newer image is out. Nothing is downloaded."/>
                            <Button x:Name="BtnExport" Content="Export..." Tag="&#xEDE1;" Style="{DynamicResource Btn}" ToolTip="Save the list as a web page (HTML) to keep, print or send"/>
                            <Button x:Name="BtnRefresh" Content="Refresh" Tag="&#xE72C;" Style="{DynamicResource Btn}" Margin="0" ToolTip="Read the compose file and status again (F5)"/>
                        </WrapPanel>
                    </Grid>
                </Border>

                <!-- Grid -->
                <Border Grid.Row="2" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Edge}" BorderThickness="1" CornerRadius="8">
                    <Grid>
                        <DataGrid x:Name="Grid" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column"
                                  GridLinesVisibility="None" BorderThickness="0" Background="Transparent"
                                  SelectionMode="Extended" SelectionUnit="FullRow" CanUserResizeRows="False" CanUserReorderColumns="False"
                                  RowHeight="30" Margin="4">
                            <DataGrid.ColumnHeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="Transparent"/>
                                    <Setter Property="Foreground" Value="{DynamicResource SoftInk}"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                    <Setter Property="Padding" Value="8,6"/>
                                    <Setter Property="BorderBrush" Value="{DynamicResource Edge}"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                </Style>
                            </DataGrid.ColumnHeaderStyle>
                            <DataGrid.CellStyle>
                                <Style TargetType="DataGridCell">
                                    <Setter Property="BorderThickness" Value="0"/>
                                    <Setter Property="Padding" Value="8,0"/>
                                    <Setter Property="Template">
                                        <Setter.Value>
                                            <ControlTemplate TargetType="DataGridCell">
                                                <Border Padding="{TemplateBinding Padding}" Background="Transparent">
                                                    <ContentPresenter VerticalAlignment="Center"/>
                                                </Border>
                                            </ControlTemplate>
                                        </Setter.Value>
                                    </Setter>
                                    <Style.Triggers>
                                        <Trigger Property="IsSelected" Value="True">
                                            <Setter Property="Foreground" Value="{DynamicResource Ink}"/>
                                        </Trigger>
                                    </Style.Triggers>
                                </Style>
                            </DataGrid.CellStyle>
                            <DataGrid.RowStyle>
                                <Style TargetType="DataGridRow">
                                    <Setter Property="Background" Value="Transparent"/>
                                    <Setter Property="ToolTip" Value="{Binding Description}"/>
                                    <Setter Property="BorderThickness" Value="4,0,0,0"/>
                                    <Setter Property="BorderBrush" Value="Transparent"/>
                                    <Style.Triggers>
                                        <Trigger Property="IsMouseOver" Value="True">
                                            <Setter Property="Background" Value="{DynamicResource Hover}"/>
                                        </Trigger>
                                        <Trigger Property="IsSelected" Value="True">
                                            <Setter Property="Background" Value="{DynamicResource Selected}"/>
                                            <Setter Property="BorderBrush" Value="{DynamicResource Accent}"/>
                                            <Setter Property="FontWeight" Value="SemiBold"/>
                                        </Trigger>
                                        <DataTrigger Binding="{Binding Description}" Value="">
                                            <Setter Property="ToolTip" Value="{x:Null}"/>
                                        </DataTrigger>
                                    </Style.Triggers>
                                </Style>
                            </DataGrid.RowStyle>
                            <DataGrid.GroupStyle>
                                <GroupStyle>
                                    <GroupStyle.ContainerStyle>
                                        <Style TargetType="GroupItem">
                                            <Setter Property="Template">
                                                <Setter.Value>
                                                    <ControlTemplate TargetType="GroupItem">
                                                        <StackPanel Margin="0,2,0,2">
                                                            <ToggleButton x:Name="Toggle" IsChecked="True" Focusable="False" Cursor="Hand">
                                                                <ToggleButton.Template>
                                                                    <ControlTemplate TargetType="ToggleButton">
                                                                        <Border Background="Transparent" Padding="4,5,4,5">
                                                                            <StackPanel Orientation="Horizontal">
                                                                                <TextBlock x:Name="Chevron" Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10"
                                                                                           VerticalAlignment="Center" Margin="2,0,8,0" Foreground="{DynamicResource SoftInk}"/>
                                                                                <Border Width="4" Height="16" CornerRadius="2" Margin="0,0,8,0" Background="{Binding Items[0].GroupColor}"/>
                                                                                <TextBlock Text="{Binding Name}" FontWeight="SemiBold" Foreground="{DynamicResource Ink}"/>
                                                                                <TextBlock Text="{Binding ItemCount, StringFormat=' ({0})'}" Foreground="{DynamicResource SoftInk}"/>
                                                                            </StackPanel>
                                                                        </Border>
                                                                        <ControlTemplate.Triggers>
                                                                            <Trigger Property="IsChecked" Value="False">
                                                                                <Setter TargetName="Chevron" Property="Text" Value="&#xE76C;"/>
                                                                            </Trigger>
                                                                        </ControlTemplate.Triggers>
                                                                    </ControlTemplate>
                                                                </ToggleButton.Template>
                                                            </ToggleButton>
                                                            <ItemsPresenter x:Name="Items"/>
                                                        </StackPanel>
                                                        <ControlTemplate.Triggers>
                                                            <Trigger SourceName="Toggle" Property="IsChecked" Value="False">
                                                                <Setter TargetName="Items" Property="Visibility" Value="Collapsed"/>
                                                            </Trigger>
                                                        </ControlTemplate.Triggers>
                                                    </ControlTemplate>
                                                </Setter.Value>
                                            </Setter>
                                        </Style>
                                    </GroupStyle.ContainerStyle>
                                </GroupStyle>
                            </DataGrid.GroupStyle>
                            <DataGrid.Columns>
                                <DataGridTemplateColumn Width="30" CanUserResize="False">
                                    <DataGridTemplateColumn.CellTemplate>
                                        <DataTemplate>
                                            <Ellipse Style="{DynamicResource Dot}" HorizontalAlignment="Center"/>
                                        </DataTemplate>
                                    </DataGridTemplateColumn.CellTemplate>
                                </DataGridTemplateColumn>
                                <DataGridTemplateColumn Header="Container" Width="225" MinWidth="200" SortMemberPath="Service">
                                    <DataGridTemplateColumn.CellTemplate>
                                        <DataTemplate>
                                            <DockPanel>
                                                <Grid DockPanel.Dock="Left" Width="20" Height="20" Margin="0,0,8,0">
                                                    <Border x:Name="Tile" CornerRadius="4" Background="{Binding GroupColor}">
                                                        <TextBlock Text="{Binding Initial}" Foreground="#FFFFFF" FontSize="11" FontWeight="Bold"
                                                                   HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                                    </Border>
                                                    <Image Source="{Binding Icon}" RenderOptions.BitmapScalingMode="HighQuality"/>
                                                </Grid>
                                                <TextBlock Text="{Binding Service}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                                            </DockPanel>
                                            <DataTemplate.Triggers>
                                                <DataTrigger Binding="{Binding HasIcon}" Value="True">
                                                    <Setter TargetName="Tile" Property="Visibility" Value="Collapsed"/>
                                                </DataTrigger>
                                            </DataTemplate.Triggers>
                                        </DataTemplate>
                                    </DataGridTemplateColumn.CellTemplate>
                                </DataGridTemplateColumn>
                                <DataGridTextColumn Header="State" Binding="{Binding StateText}" Width="110" MinWidth="100"/>
                                <DataGridTextColumn Header="Since" Binding="{Binding Since}" Width="110" MinWidth="100"/>
                                <DataGridTemplateColumn Header="Web page" Width="140" MinWidth="120" SortMemberPath="Url">
                                    <DataGridTemplateColumn.CellTemplate>
                                        <DataTemplate>
                                            <Button Style="{DynamicResource LinkBtn}" Content="{Binding Ports}" Tag="{Binding Url}" ToolTip="{Binding Url}"
                                                    Visibility="{Binding HasUrl, Converter={StaticResource B2V}}"/>
                                        </DataTemplate>
                                    </DataGridTemplateColumn.CellTemplate>
                                </DataGridTemplateColumn>
                                <DataGridTextColumn Header="Image" Binding="{Binding Image}" Width="*" MinWidth="150">
                                    <DataGridTextColumn.ElementStyle>
                                        <Style TargetType="TextBlock"><Setter Property="Foreground" Value="{DynamicResource SoftInk}"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/><Setter Property="ToolTip" Value="{Binding Image}"/></Style>
                                    </DataGridTextColumn.ElementStyle>
                                </DataGridTextColumn>
                                <DataGridTextColumn Header="Note" Binding="{Binding Note}" Width="240" MinWidth="220">
                                    <DataGridTextColumn.ElementStyle>
                                        <Style TargetType="TextBlock"><Setter Property="Foreground" Value="{DynamicResource NoteInk}"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/><Setter Property="ToolTip" Value="{Binding Note}"/></Style>
                                    </DataGridTextColumn.ElementStyle>
                                </DataGridTextColumn>
                            </DataGrid.Columns>
                            <DataGrid.ContextMenu>
                                <ContextMenu x:Name="RowMenu">
                                    <MenuItem x:Name="MnuStart" Header="Start"/>
                                    <MenuItem x:Name="MnuStop" Header="Stop"/>
                                    <MenuItem x:Name="MnuRestart" Header="Restart"/>
                                    <Separator/>
                                    <MenuItem x:Name="MnuUpdate" Header="Update (pull and recreate)"/>
                                    <MenuItem x:Name="MnuRecreate" Header="Recreate"/>
                                    <Separator/>
                                    <MenuItem x:Name="MnuConfigure" Header="Configure..."/>
                                    <MenuItem x:Name="MnuLogs" Header="Logs"/>
                                    <MenuItem x:Name="MnuOpen" Header="Open web page"/>
                                    <MenuItem x:Name="MnuSource" Header="Source page"/>
                                    <MenuItem x:Name="MnuCopy" Header="Copy name"/>
                                    <MenuItem x:Name="MnuSourceList" Header="Edit source links..." ToolTip="Your own list of project pages, kept on this PC"/>
                                    <Separator/>
                                    <MenuItem x:Name="MnuRemove" Header="Remove container..."/>
                                </ContextMenu>
                            </DataGrid.ContextMenu>
                        </DataGrid>
                        <ListBox x:Name="Cards" Visibility="Collapsed" BorderThickness="0" Background="Transparent" Margin="6,2,2,2"
                                 SelectionMode="Extended" IsSynchronizedWithCurrentItem="False"
                                 ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.CanContentScroll="False"
                                 VirtualizingPanel.IsVirtualizing="False">
                            <ListBox.ItemsPanel>
                                <ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate>
                            </ListBox.ItemsPanel>
                            <ListBox.GroupStyle>
                                <GroupStyle>
                                    <GroupStyle.HeaderTemplate>
                                        <DataTemplate>
                                            <StackPanel Orientation="Horizontal" Margin="2,8,0,8">
                                                <Border Width="4" Height="16" CornerRadius="2" Margin="0,0,8,0" Background="{Binding Items[0].GroupColor}"/>
                                                <TextBlock Text="{Binding Name}" FontWeight="SemiBold" Foreground="{DynamicResource Ink}"/>
                                                <TextBlock Text="{Binding ItemCount, StringFormat=' ({0})'}" Foreground="{DynamicResource SoftInk}"/>
                                            </StackPanel>
                                        </DataTemplate>
                                    </GroupStyle.HeaderTemplate>
                                </GroupStyle>
                            </ListBox.GroupStyle>
                            <ListBox.ItemContainerStyle>
                                <Style TargetType="ListBoxItem">
                                    <Setter Property="Margin" Value="0,0,8,8"/>
                                    <Setter Property="Template">
                                        <Setter.Value>
                                            <ControlTemplate TargetType="ListBoxItem">
                                                <Border x:Name="Sel" BorderThickness="2" BorderBrush="Transparent" CornerRadius="10" Background="Transparent">
                                                    <ContentPresenter/>
                                                </Border>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="Sel" Property="BorderBrush" Value="{DynamicResource Edge}"/>
                                                    </Trigger>
                                                    <Trigger Property="IsSelected" Value="True">
                                                        <Setter TargetName="Sel" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Setter.Value>
                                    </Setter>
                                </Style>
                            </ListBox.ItemContainerStyle>
                            <ListBox.ItemTemplate>
                                <DataTemplate>
                                    <Border x:Name="Card" Width="246" Height="120" CornerRadius="8" Background="{DynamicResource Card}"
                                            BorderBrush="{DynamicResource Edge}" BorderThickness="1" ToolTip="{Binding Description}">
                                        <Grid>
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="4"/>
                                                <RowDefinition Height="*"/>
                                            </Grid.RowDefinitions>
                                            <Border CornerRadius="7,7,0,0" Background="{Binding GroupColor}"/>
                                            <Grid Grid.Row="1" Margin="10,8,6,6">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="Auto"/>
                                                    <ColumnDefinition Width="*"/>
                                                </Grid.ColumnDefinitions>
                                                <Grid.RowDefinitions>
                                                    <RowDefinition Height="*"/>
                                                    <RowDefinition Height="Auto"/>
                                                </Grid.RowDefinitions>
                                                <Grid Width="36" Height="36" VerticalAlignment="Top" Margin="0,0,10,0">
                                                    <Border x:Name="Tile" CornerRadius="8" Background="{Binding GroupColor}">
                                                        <TextBlock Text="{Binding Initial}" Foreground="#FFFFFF" FontSize="17" FontWeight="SemiBold"
                                                                   HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                                    </Border>
                                                    <Image Source="{Binding Icon}" RenderOptions.BitmapScalingMode="HighQuality"/>
                                                </Grid>
                                                <StackPanel Grid.Column="1">
                                                    <DockPanel>
                                                        <Ellipse Style="{DynamicResource Dot}" DockPanel.Dock="Right" Margin="6,0,4,0" VerticalAlignment="Center"/>
                                                        <TextBlock Text="{Binding Service}" FontWeight="SemiBold" FontSize="14" TextTrimming="CharacterEllipsis"/>
                                                    </DockPanel>
                                                    <StackPanel Orientation="Horizontal" Margin="0,2,0,0">
                                                        <TextBlock Text="{Binding StateText}" Foreground="{DynamicResource SoftInk}" FontSize="12"/>
                                                        <TextBlock x:Name="SinceText" Text="{Binding Since, StringFormat='  ·  {0}'}" Foreground="{DynamicResource SoftInk}"
                                                                   FontSize="12" TextTrimming="CharacterEllipsis" MaxWidth="120"/>
                                                    </StackPanel>
                                                    <TextBlock Text="{Binding Note}" Foreground="{DynamicResource NoteInk}" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
                                                </StackPanel>
                                                <DockPanel Grid.Row="1" Grid.ColumnSpan="2" LastChildFill="False" Margin="0,4,0,0">
                                                    <Button DockPanel.Dock="Left" Style="{DynamicResource LinkBtn}" Content="{Binding Ports}" Tag="{Binding Url}" ToolTip="{Binding Url}"
                                                            VerticalAlignment="Center" Visibility="{Binding HasUrl, Converter={StaticResource B2V}}"/>
                                                    <Button x:Name="BLogs" DockPanel.Dock="Right" Style="{DynamicResource IconBtn}" Tag="&#xE9F9;" CommandParameter="logs" ToolTip="Logs"/>
                                                    <Button x:Name="BConf" DockPanel.Dock="Right" Style="{DynamicResource IconBtn}" Tag="&#xE713;" CommandParameter="configure" ToolTip="Configure"/>
                                                    <Button x:Name="BStop" DockPanel.Dock="Right" Style="{DynamicResource IconBtn}" Tag="&#xE71A;" CommandParameter="stop" ToolTip="Stop"/>
                                                    <Button x:Name="BStart" DockPanel.Dock="Right" Style="{DynamicResource IconBtn}" Tag="&#xE768;" CommandParameter="start" ToolTip="Start"/>
                                                </DockPanel>
                                            </Grid>
                                        </Grid>
                                    </Border>
                                    <DataTemplate.Triggers>
                                        <DataTrigger Binding="{Binding HasIcon}" Value="True">
                                            <Setter TargetName="Tile" Property="Visibility" Value="Collapsed"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding IsRunning}" Value="True">
                                            <Setter TargetName="BStart" Property="Visibility" Value="Collapsed"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding IsRunning}" Value="False">
                                            <Setter TargetName="BStop" Property="Visibility" Value="Collapsed"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding HasContainer}" Value="False">
                                            <Setter TargetName="BLogs" Property="Visibility" Value="Collapsed"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding InCompose}" Value="False">
                                            <Setter TargetName="BConf" Property="Visibility" Value="Collapsed"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding Since}" Value="">
                                            <Setter TargetName="SinceText" Property="Visibility" Value="Collapsed"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding Description}" Value="">
                                            <Setter TargetName="Card" Property="ToolTip" Value="{x:Null}"/>
                                        </DataTrigger>
                                    </DataTemplate.Triggers>
                                </DataTemplate>
                            </ListBox.ItemTemplate>
                        </ListBox>
                        <TextBlock x:Name="TxtEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{DynamicResource SoftInk}"
                                   TextWrapping="Wrap" TextAlignment="Center" MaxWidth="420" Visibility="Collapsed"/>
                    </Grid>
                </Border>
            </Grid>
        </Grid>

        <!-- Activity log -->
        <GridSplitter x:Name="LogSplitter" Grid.Row="3" Height="6" HorizontalAlignment="Stretch" Background="Transparent" ResizeDirection="Rows"/>
        <Border x:Name="LogPane" Grid.Row="4" Background="{DynamicResource Navy}" CornerRadius="8" Margin="12,0,12,8">
            <DockPanel>
                <Grid DockPanel.Dock="Top" Margin="12,6,8,0">
                    <TextBlock Text="Activity" Foreground="#CFE0F5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                        <Button x:Name="BtnLogCopy" Content="Copy" Style="{DynamicResource LinkBtn}" Foreground="#9CC3F0" Margin="0,0,14,0"/>
                        <Button x:Name="BtnLogClear" Content="Clear" Style="{DynamicResource LinkBtn}" Foreground="#9CC3F0"/>
                    </StackPanel>
                </Grid>
                <TextBox x:Name="TxtLog" IsReadOnly="True" BorderThickness="0" Background="Transparent" Foreground="#E3ECF7"
                         FontFamily="Consolas" FontSize="12" Margin="8,4,8,8" TextWrapping="NoWrap"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
            </DockPanel>
        </Border>

        <!-- Status bar -->
        <Border Grid.Row="5" Background="{DynamicResource Card}" BorderBrush="{DynamicResource Edge}" BorderThickness="0,1,0,0" Padding="14,5">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtStatus" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Foreground="{DynamicResource SoftInk}"/>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <ProgressBar x:Name="PrgBusy" Width="110" Height="6" IsIndeterminate="True" Visibility="Collapsed" Margin="0,0,10,0"/>
                    <TextBlock x:Name="TxtBusy" VerticalAlignment="Center" Margin="0,0,10,0" Foreground="{DynamicResource SoftInk}"/>
                    <Button x:Name="BtnCancel" Content="Cancel" Style="{DynamicResource LinkBtn}" Visibility="Collapsed" Margin="0,0,14,0"/>
                    <CheckBox x:Name="ChkActivity" Content="Activity" VerticalAlignment="Center" ToolTip="Show or hide the activity log"/>
                </StackPanel>
            </Grid>
        </Border>
    </Grid>
</Window>
'@

$window = New-XamlObject $mainXaml
$ui = @{}
foreach ($name in 'ImgLogo', 'HeaderTitle', 'HeaderButtons', 'TxtSubtitle', 'TxtProject', 'CmbMachine', 'BtnSend', 'BdEnvFile', 'TxtEnvFile', 'CmbRecent', 'PnlRecent', 'TxtRecentCaption', 'BtnBrowse', 'BtnEditCompose', 'BtnEditEnv', 'BtnCheck', 'BtnDisk', 'BtnFolder', 'BtnSettings', 'BtnHelp', 'BtnAbout',
    'Banner', 'BannerGlyph', 'BannerText', 'BannerAction', 'BannerRetry',
    'LstGroups', 'TxtSearch', 'BtnClearSearch', 'SearchHint', 'CmbState', 'BtnView', 'BtnPortainer', 'BtnStart', 'BtnStop', 'BtnRestart', 'BtnUpdate', 'BtnConfigure', 'BtnLogs', 'BtnSource', 'BtnOpen',
    'TxtGroupName', 'TxtGroupInfo', 'BtnAutoGroup', 'BtnApply', 'BtnGroupStart', 'BtnGroupStop', 'BtnGroupUpdate', 'BtnRemoveOrphans', 'BtnCheckUpdates', 'BtnExport', 'BtnRefresh',
    'Grid', 'Cards', 'TxtEmpty', 'RowMenu', 'MnuStart', 'MnuStop', 'MnuRestart', 'MnuUpdate', 'MnuRecreate', 'MnuConfigure', 'MnuLogs', 'MnuOpen', 'MnuSource', 'MnuCopy', 'MnuSourceList', 'MnuRemove',
    'LogRow', 'LogSplitter', 'LogPane', 'BtnLogCopy', 'BtnLogClear', 'TxtLog', 'TxtStatus', 'PrgBusy', 'TxtBusy', 'BtnCancel', 'ChkActivity') {
    $ui[$name] = $window.FindName($name)
}
if (-not $ui.MnuStart) {
    # Names inside a ContextMenu can sit outside the window's name scope.
    foreach ($item in $ui.Grid.ContextMenu.Items) { if ($item.Name) { $ui[$item.Name] = $item } }
}
if (-not $ui.RowMenu) { $ui.RowMenu = $ui.Grid.ContextMenu }
Set-MenuTheme $ui.RowMenu $window
$window.Title = "$script:AppName v$script:AppVersion"

