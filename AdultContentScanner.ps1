Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()

$script:results = @()
$script:previewPaths = @{}
$script:scanPath = $null
$script:previewDirs = @()
$script:loadedPreviewImages = New-Object System.Collections.ArrayList

function Read-PreviewImage([string]$path) {
    $source = [System.Drawing.Image]::FromFile($path)
    try {
        $copy = New-Object System.Drawing.Bitmap($source)
        [void]$script:loadedPreviewImages.Add($copy)
        return $copy
    } finally { $source.Dispose() }
}

function Clear-SessionPreviews {
    foreach ($image in $script:loadedPreviewImages) { $image.Dispose() }
    $script:loadedPreviewImages.Clear()
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    foreach ($dir in $script:previewDirs) {
        $full = [IO.Path]::GetFullPath($dir)
        if (([IO.Path]::GetDirectoryName($full) -ne $tempRoot) -or
            ([IO.Path]::GetFileName($full) -notmatch '^visual-previews-[0-9a-f-]{36}$')) { continue }
        if (Test-Path -LiteralPath $full) {
            try { Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction Stop }
            catch { Write-Warning "Could not clean preview folder: $full" }
        }
    }
}
$script:hoverForm = $null

$adultTerms = @(
    'porn','porno','xxx','x-rated','x rated','nsfw','adult','hentai','sex','sexual',
    'nude','nudes','nudity','naked','onlyfans','rule34','redgifs','erotic','explicit',
    'brazzers','playboy','pornhub','xvideos','xnxx','bukkake','bdsm','fetish'
)
$mediaExtensions = @('.jpg','.jpeg','.png','.gif','.bmp','.webp','.mp4','.mkv','.avi','.mov','.wmv','.webm','.m4v')

function Get-FlagReason([string]$text) {
    $lower = $text.ToLowerInvariant()
    $matches = @($adultTerms | Where-Object { $lower.Contains($_) })
    if ($matches.Count -gt 0) { return ($matches -join ', ') }
    return $null
}

# Turns the comma-separated ignore boxes into a clean list. The grey hint text counts as empty.
function Get-IgnoredFolders {
    if ($ignoreFolders.Text -eq $ignoreFolders.Tag) { return }
    $ignoreFolders.Text -split ',' | ForEach-Object { $_.Replace('"','').Replace('/','\').Trim().Trim('\').ToLowerInvariant() } | Where-Object { $_ }
}

function Get-IgnoredExtensions {
    if ($ignoreExt.Text -eq $ignoreExt.Tag) { return }
    $ignoreExt.Text -split ',' | ForEach-Object { $_.Replace('"','').Trim().TrimStart('*').TrimStart('.').ToLowerInvariant() } | Where-Object { $_ } | ForEach-Object { ".$_" }
}

# An entry is a folder name found anywhere below the scanned folder, or a full path such as D:\Photos\Work.
function Test-IgnoredFolder([string]$directory, [string]$root, [string[]]$ignored) {
    if (-not $ignored) { return $false }
    $full = $directory.ToLowerInvariant().TrimEnd('\')
    $names = $full.Substring([Math]::Min($full.Length, $root.TrimEnd('\').Length)) -split '\\'
    foreach ($entry in $ignored) {
        if ($names -contains $entry) { return $true }
        if ($entry.Contains('\') -and "$full\".StartsWith("$entry\", [StringComparison]::Ordinal)) { return $true }
    }
    return $false
}

function Format-Size([long]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N2} GB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N2} MB' -f ($bytes / 1MB)) }
    if ($bytes -ge 1KB) { return ('{0:N2} KB' -f ($bytes / 1KB)) }
    return "$bytes B"
}

function New-BlurredImage([string]$path) {
    $source = [System.Drawing.Image]::FromFile($path)
    $small = New-Object System.Drawing.Bitmap 18, 12
    $g = [System.Drawing.Graphics]::FromImage($small)
    $g.DrawImage($source, 0, 0, 18, 12)
    $g.Dispose()
    $blur = New-Object System.Drawing.Bitmap 110, 80
    $g2 = [System.Drawing.Graphics]::FromImage($blur)
    $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g2.DrawImage($small, 0, 0, 110, 80)
    $g2.Dispose()
    $small.Dispose()
    $source.Dispose()
    return $blur
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Local Content Scanner'
$form.Size = New-Object System.Drawing.Size(1120, 700)
$form.MinimumSize = New-Object System.Drawing.Size(900, 550)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [System.Drawing.Color]::FromArgb(248,249,252)

$title = New-Object System.Windows.Forms.Label
$title.Text = 'Local 18+ Content Scanner'
$title.Font = New-Object System.Drawing.Font('Segoe UI', 18, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(24, 18)
$title.AutoSize = $true
$form.Controls.Add($title)

$sub = New-Object System.Windows.Forms.Label
$sub.Text = 'Private review tool • scans names, images, and sampled video frames locally • never uploads, moves, or deletes files'
$sub.ForeColor = [System.Drawing.Color]::DimGray
$sub.Location = New-Object System.Drawing.Point(27, 54)
$sub.AutoSize = $true
$form.Controls.Add($sub)

$pathBox = New-Object System.Windows.Forms.TextBox
$pathBox.Location = New-Object System.Drawing.Point(27, 91)
$pathBox.Size = New-Object System.Drawing.Size(760, 28)
$pathBox.Anchor = 'Top,Left,Right'
$pathBox.Text = [Environment]::GetFolderPath('MyPictures')
$form.Controls.Add($pathBox)

$downloads = New-Object System.Windows.Forms.Button
$downloads.Text = 'Downloads'
$downloads.Location = New-Object System.Drawing.Point(27, 125)
$downloads.Size = New-Object System.Drawing.Size(95, 28)
$form.Controls.Add($downloads)
$usb = New-Object System.Windows.Forms.Button
$usb.Text = 'USB drives'
$usb.Location = New-Object System.Drawing.Point(127, 125)
$usb.Size = New-Object System.Drawing.Size(95, 28)
$form.Controls.Add($usb)
$thresholdLabel = New-Object System.Windows.Forms.Label
$thresholdLabel.Text = 'AI threshold:'
$thresholdLabel.Location = New-Object System.Drawing.Point(235, 130)
$thresholdLabel.AutoSize = $true
$form.Controls.Add($thresholdLabel)
$thresholdBox = New-Object System.Windows.Forms.NumericUpDown
$thresholdBox.Location = New-Object System.Drawing.Point(310, 125)
$thresholdBox.Size = New-Object System.Drawing.Size(60, 25)
$thresholdBox.Minimum = 10
$thresholdBox.Maximum = 80
$thresholdBox.Value = 10
$thresholdBox.DecimalPlaces = 0
$form.Controls.Add($thresholdBox)
$frameLabel = New-Object System.Windows.Forms.Label
$frameLabel.Text = 'Video frames:'
$frameLabel.Location = New-Object System.Drawing.Point(380, 130)
$frameLabel.AutoSize = $true
$form.Controls.Add($frameLabel)
$frameCountBox = New-Object System.Windows.Forms.NumericUpDown
$frameCountBox.Location = New-Object System.Drawing.Point(455, 125)
$frameCountBox.Size = New-Object System.Drawing.Size(55, 25)
$frameCountBox.Minimum = 1
$frameCountBox.Maximum = 1000
$frameCountBox.Value = 20
$form.Controls.Add($frameCountBox)
$ignoreFolders = New-Object System.Windows.Forms.TextBox
$ignoreFolders.Location = New-Object System.Drawing.Point(520, 125)
$ignoreFolders.Size = New-Object System.Drawing.Size(220, 25)
$ignoreFolders.Text = 'Ignore folders (optional)'
$ignoreFolders.Tag = $ignoreFolders.Text
$form.Controls.Add($ignoreFolders)
$ignoreExt = New-Object System.Windows.Forms.TextBox
$ignoreExt.Location = New-Object System.Drawing.Point(750, 125)
$ignoreExt.Size = New-Object System.Drawing.Size(180, 25)
$ignoreExt.Text = 'Ignore extensions (optional)'
$ignoreExt.Tag = $ignoreExt.Text
$form.Controls.Add($ignoreExt)
$ignoreFolders.Add_GotFocus({ if ($ignoreFolders.Text -eq $ignoreFolders.Tag) { $ignoreFolders.Clear() } })
$ignoreFolders.Add_LostFocus({ if ([string]::IsNullOrWhiteSpace($ignoreFolders.Text)) { $ignoreFolders.Text = $ignoreFolders.Tag } })
$ignoreExt.Add_GotFocus({ if ($ignoreExt.Text -eq $ignoreExt.Tag) { $ignoreExt.Clear() } })
$ignoreExt.Add_LostFocus({ if ([string]::IsNullOrWhiteSpace($ignoreExt.Text)) { $ignoreExt.Text = $ignoreExt.Tag } })

$folderChooser = New-Object System.Windows.Forms.Button
$folderChooser.Text = 'Choose folders...'
$folderChooser.Location = New-Object System.Drawing.Point(520, 153)
$folderChooser.Size = New-Object System.Drawing.Size(110, 26)
$form.Controls.Add($folderChooser)
$extensionChooser = New-Object System.Windows.Forms.Button
$extensionChooser.Text = 'Choose extensions...'
$extensionChooser.Location = New-Object System.Drawing.Point(635, 153)
$extensionChooser.Size = New-Object System.Drawing.Size(130, 26)
$form.Controls.Add($extensionChooser)
$viewLabel = New-Object System.Windows.Forms.Label
$viewLabel.Text = 'Record view:'
$viewLabel.Location = New-Object System.Drawing.Point(780, 158)
$viewLabel.AutoSize = $true
$form.Controls.Add($viewLabel)
$viewMode = New-Object System.Windows.Forms.ComboBox
$viewMode.Location = New-Object System.Drawing.Point(850, 153)
$viewMode.Size = New-Object System.Drawing.Size(110, 26)
$viewMode.DropDownStyle = 'DropDownList'
[void]$viewMode.Items.Add('List')
[void]$viewMode.Items.Add('Details')
[void]$viewMode.Items.Add('Small icons')
[void]$viewMode.Items.Add('Medium icons')
[void]$viewMode.Items.Add('Large icons')
[void]$viewMode.Items.Add('Extra large icons')
[void]$viewMode.Items.Add('Tiles')
[void]$viewMode.Items.Add('Content')
$viewMode.SelectedIndex = 0
$form.Controls.Add($viewMode)
$performanceMode = New-Object System.Windows.Forms.CheckBox
$performanceMode.Text = 'Performance mode'
$performanceMode.Location = New-Object System.Drawing.Point(970, 153)
$performanceMode.AutoSize = $true
$form.Controls.Add($performanceMode)
$performanceMode.Visible = $false
$mediaMode = New-Object System.Windows.Forms.ComboBox
$mediaMode.Location = New-Object System.Drawing.Point(935, 125)
$mediaMode.Size = New-Object System.Drawing.Size(115, 25)
$mediaMode.DropDownStyle = 'DropDownList'
[void]$mediaMode.Items.Add('Pictures + videos')
[void]$mediaMode.Items.Add('Pictures only')
[void]$mediaMode.Items.Add('Videos only')
$mediaMode.SelectedIndex = 0
$form.Controls.Add($mediaMode)

$choose = New-Object System.Windows.Forms.Button
$choose.Text = 'Choose folder'
$choose.Location = New-Object System.Drawing.Point(800, 89)
$choose.Size = New-Object System.Drawing.Size(120, 32)
$choose.Anchor = 'Top,Right'
$form.Controls.Add($choose)

$scan = New-Object System.Windows.Forms.Button
$scan.Text = 'Scan'
$scan.Location = New-Object System.Drawing.Point(930, 89)
$scan.Size = New-Object System.Drawing.Size(120, 32)
$scan.Anchor = 'Top,Right'
$scan.BackColor = [System.Drawing.Color]::FromArgb(36,99,235)
$scan.ForeColor = [System.Drawing.Color]::White
$scan.FlatStyle = 'Flat'
$form.Controls.Add($scan)

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point(27, 185)
$grid.Size = New-Object System.Drawing.Size(1023, 380)
$grid.Anchor = 'Top,Bottom,Left,Right'
$grid.ReadOnly = $true
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.SelectionMode = 'FullRowSelect'
$grid.MultiSelect = $true
$grid.AutoSizeColumnsMode = 'Fill'
$grid.RowTemplate.Height = 90
$grid.BackgroundColor = [System.Drawing.Color]::White
$grid.BorderStyle = 'Fixed3D'
$grid.EnableHeadersVisualStyles = $false
$grid.Columns.Add('Name','File') | Out-Null
$grid.Columns.Add('Path','Location') | Out-Null
$grid.Columns.Add('Type','Type') | Out-Null
$grid.Columns.Add('Size','Size') | Out-Null
$grid.Columns.Add('Quality','Quality') | Out-Null
$grid.Columns.Add('Confidence','Confidence') | Out-Null
$grid.Columns.Add('Reason','Matched terms') | Out-Null
$thumbnailColumn = New-Object System.Windows.Forms.DataGridViewImageColumn
$thumbnailColumn.Name = 'Thumbnail'
$thumbnailColumn.HeaderText = 'Thumbnail'
$thumbnailColumn.ImageLayout = 'Zoom'
$thumbnailColumn.Width = 110
$thumbnailColumn.MinimumWidth = 110
$grid.Columns.Add($thumbnailColumn) | Out-Null
$eyeColumn = New-Object System.Windows.Forms.DataGridViewButtonColumn
$eyeColumn.Name = 'Eye'
$eyeColumn.HeaderText = 'View'
$eyeColumn.Text = 'View'
$eyeColumn.UseColumnTextForButtonValue = $true
$eyeColumn.Width = 60
$grid.Columns.Add($eyeColumn) | Out-Null
$grid.Columns['Thumbnail'].Visible = $false
$grid.Columns['Eye'].Visible = $false
$grid.RowTemplate.Height = 24
$form.Controls.Add($grid)

$searchBox = New-Object System.Windows.Forms.TextBox
$searchBox.Location = New-Object System.Drawing.Point(27, 153)
$searchBox.Size = New-Object System.Drawing.Size(300, 25)
$searchBox.Text = 'Search results...'
$searchBox.ForeColor = [System.Drawing.Color]::Gray
$form.Controls.Add($searchBox)
$searchBox.Add_GotFocus({ if ($searchBox.Text -eq 'Search results...') { $searchBox.Clear(); $searchBox.ForeColor = [System.Drawing.Color]::Black } })
$searchBox.Add_LostFocus({ if ([string]::IsNullOrWhiteSpace($searchBox.Text)) { $searchBox.Text = 'Search results...'; $searchBox.ForeColor = [System.Drawing.Color]::Gray } })
$searchBox.Add_TextChanged({
    $query = if ($searchBox.Text -eq 'Search results...') { '' } else { $searchBox.Text.Trim().ToLowerInvariant() }
    foreach ($row in $grid.Rows) {
        $file = [string]$row.Cells['File'].Value
        $path = [string]$row.Cells['Location'].Value
        $row.Visible = (-not $query) -or $file.ToLowerInvariant().Contains($query) -or $path.ToLowerInvariant().Contains($query)
    }
})
$confidenceLabel = New-Object System.Windows.Forms.Label
$confidenceLabel.Text = 'Min confidence:'
$confidenceLabel.Location = New-Object System.Drawing.Point(340, 158)
$confidenceLabel.AutoSize = $true
$form.Controls.Add($confidenceLabel)
$confidenceBox = New-Object System.Windows.Forms.NumericUpDown
$confidenceBox.Location = New-Object System.Drawing.Point(435, 153)
$confidenceBox.Size = New-Object System.Drawing.Size(60, 25)
$confidenceBox.Minimum = 0
$confidenceBox.Maximum = 80
$confidenceBox.Value = 0
$form.Controls.Add($confidenceBox)
$confidenceBox.Add_ValueChanged({
    $minimum = [double]$confidenceBox.Value
    foreach ($row in $grid.Rows) {
        $value = 0.0
        [double]::TryParse(([string]$row.Cells['Confidence'].Value -replace '%',''), [ref]$value) | Out-Null
        if ($searchBox.Text -eq 'Search results...') { $query = '' } else { $query = $searchBox.Text.Trim().ToLowerInvariant() }
        $matchText = (-not $query) -or ([string]$row.Cells['File'].Value).ToLowerInvariant().Contains($query) -or ([string]$row.Cells['Location'].Value).ToLowerInvariant().Contains($query)
        $row.Visible = $matchText -and ($value -ge $minimum)
    }
})
$searchBox.Visible = $false
$confidenceLabel.Visible = $false
$confidenceBox.Visible = $false
$viewMode.Add_SelectedIndexChanged({
    $mode = [string]$viewMode.SelectedItem
    $details = ($mode -ne 'List')
    $grid.Columns['Thumbnail'].Visible = $details
    $grid.Columns['Eye'].Visible = $details
    if ($mode -eq 'Small icons') { $grid.RowTemplate.Height = 45 }
    elseif ($mode -eq 'Medium icons') { $grid.RowTemplate.Height = 75 }
    elseif ($mode -eq 'Large icons') { $grid.RowTemplate.Height = 110 }
    elseif ($mode -eq 'Extra large icons') { $grid.RowTemplate.Height = 150 }
    elseif ($mode -eq 'Tiles') { $grid.RowTemplate.Height = 120 }
    elseif ($mode -eq 'Content') { $grid.RowTemplate.Height = 90 }
    elseif ($mode -eq 'Details') { $grid.RowTemplate.Height = 90 }
    else { $grid.RowTemplate.Height = 24 }
    foreach ($row in $grid.Rows) { $row.Height = $grid.RowTemplate.Height }
    $grid.Refresh()
})

$status = New-Object System.Windows.Forms.Label
$status.Text = 'Choose a folder and click Scan.'
$status.Location = New-Object System.Drawing.Point(27, 580)
$status.Anchor = 'Bottom,Left'
$status.AutoSize = $false
$status.Size = New-Object System.Drawing.Size(350, 32)
$status.AutoEllipsis = $true
$form.Controls.Add($status)

$open = New-Object System.Windows.Forms.Button
$open.Text = 'Open selected'
$open.Location = New-Object System.Drawing.Point(665, 575)
$open.Size = New-Object System.Drawing.Size(120, 32)
$open.Anchor = 'Bottom,Right'
$form.Controls.Add($open)

$reveal = New-Object System.Windows.Forms.Button
$reveal.Text = 'Show in Explorer'
$reveal.Location = New-Object System.Drawing.Point(795, 575)
$reveal.Size = New-Object System.Drawing.Size(125, 32)
$reveal.Anchor = 'Bottom,Right'
$form.Controls.Add($reveal)

$export = New-Object System.Windows.Forms.Button
$export.Text = 'Export CSV'
$export.Location = New-Object System.Drawing.Point(930, 575)
$export.Size = New-Object System.Drawing.Size(120, 32)
$export.Anchor = 'Bottom,Right'
$form.Controls.Add($export)

$visual = New-Object System.Windows.Forms.Button
$visual.Text = 'Visual AI Scan'
$visual.Location = New-Object System.Drawing.Point(525, 575)
$visual.Size = New-Object System.Drawing.Size(130, 32)
$visual.Anchor = 'Bottom,Right'
$visual.BackColor = [System.Drawing.Color]::FromArgb(124,58,237)
$visual.ForeColor = [System.Drawing.Color]::White
$visual.FlatStyle = 'Flat'
$form.Controls.Add($visual)

$preview = New-Object System.Windows.Forms.Button
$preview.Text = 'Preview selected'
$preview.Location = New-Object System.Drawing.Point(395, 575)
$preview.Size = New-Object System.Drawing.Size(120, 32)
$preview.Anchor = 'Bottom,Right'
$form.Controls.Add($preview)

$unblurred = New-Object System.Windows.Forms.CheckBox
$unblurred.Text = 'Show unblurred preview'
$unblurred.Location = New-Object System.Drawing.Point(27, 615)
$unblurred.Anchor = 'Bottom,Left'
$unblurred.AutoSize = $true
$unblurred.Checked = $false

$darkMode = New-Object System.Windows.Forms.CheckBox
$darkMode.Text = 'Dark theme'
$darkMode.Location = New-Object System.Drawing.Point(190, 615)
$darkMode.Anchor = 'Bottom,Left'
$darkMode.AutoSize = $true
$form.Controls.Add($darkMode)
$exportSelectedOnly = New-Object System.Windows.Forms.CheckBox
$exportSelectedOnly.Text = 'Export selected only'
$exportSelectedOnly.Location = New-Object System.Drawing.Point(430, 615)
$exportSelectedOnly.Anchor = 'Bottom,Left'
$exportSelectedOnly.AutoSize = $true
$form.Controls.Add($exportSelectedOnly)
$darkMode.Add_CheckedChanged({
    $dark = $darkMode.Checked
    $form.BackColor = if ($dark) { [System.Drawing.Color]::FromArgb(32,32,36) } else { [System.Drawing.Color]::FromArgb(248,249,252) }
    foreach ($control in $form.Controls) {
        if ($control -is [System.Windows.Forms.TextBox] -or $control -is [System.Windows.Forms.NumericUpDown]) {
            $control.BackColor = if ($dark) { [System.Drawing.Color]::FromArgb(55,55,60) } else { [System.Drawing.Color]::White }
            $control.ForeColor = if ($dark) { [System.Drawing.Color]::White } else { [System.Drawing.Color]::Black }
        } elseif ($control -is [System.Windows.Forms.Label] -or $control -is [System.Windows.Forms.CheckBox]) {
            $control.BackColor = $form.BackColor
            $control.ForeColor = if ($dark) { [System.Drawing.Color]::White } else { [System.Drawing.Color]::Black }
        } elseif ($control -is [System.Windows.Forms.Button]) {
            $control.FlatStyle = 'Flat'
            $control.FlatAppearance.BorderColor = if ($dark) { [System.Drawing.Color]::FromArgb(90,90,100) } else { [System.Drawing.Color]::FromArgb(205,210,220) }
            if ($control -eq $scan) { $control.BackColor = [System.Drawing.Color]::FromArgb(37,99,235); $control.ForeColor = [System.Drawing.Color]::White }
            elseif ($control -eq $visual) { $control.BackColor = [System.Drawing.Color]::FromArgb(124,58,237); $control.ForeColor = [System.Drawing.Color]::White }
            else { $control.BackColor = if ($dark) { [System.Drawing.Color]::FromArgb(55,55,65) } else { [System.Drawing.Color]::White }; $control.ForeColor = if ($dark) { [System.Drawing.Color]::White } else { [System.Drawing.Color]::FromArgb(25,25,30) } }
        }
    }
    $grid.BackgroundColor = if ($dark) { [System.Drawing.Color]::FromArgb(48,48,52) } else { [System.Drawing.Color]::White }
    $grid.ForeColor = if ($dark) { [System.Drawing.Color]::White } else { [System.Drawing.Color]::Black }
    $grid.ColumnHeadersDefaultCellStyle.BackColor = if ($dark) { [System.Drawing.Color]::FromArgb(65,65,70) } else { [System.Drawing.Color]::White }
    $grid.ColumnHeadersDefaultCellStyle.ForeColor = if ($dark) { [System.Drawing.Color]::White } else { [System.Drawing.Color]::Black }
    $grid.DefaultCellStyle.BackColor = if ($dark) { [System.Drawing.Color]::FromArgb(42,42,48) } else { [System.Drawing.Color]::White }
    $grid.DefaultCellStyle.ForeColor = if ($dark) { [System.Drawing.Color]::White } else { [System.Drawing.Color]::Black }
    $grid.DefaultCellStyle.SelectionBackColor = if ($dark) { [System.Drawing.Color]::FromArgb(37,99,180) } else { [System.Drawing.Color]::FromArgb(30,110,220) }
    $grid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $grid.AlternatingRowsDefaultCellStyle.BackColor = if ($dark) { [System.Drawing.Color]::FromArgb(48,48,55) } else { [System.Drawing.Color]::FromArgb(247,248,252) }
})


$choose.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Select a folder to scan'
    $dialog.ShowNewFolderButton = $false
    if ($dialog.ShowDialog() -eq 'OK') { $pathBox.Text = $dialog.SelectedPath }
})
$folderChooser.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Choose a folder to exclude'
    if ($dialog.ShowDialog() -eq 'OK') {
        if ($ignoreFolders.Text -eq $ignoreFolders.Tag) { $ignoreFolders.Clear() }
        if ($ignoreFolders.Text.Trim()) { $ignoreFolders.AppendText(',') }
        $ignoreFolders.AppendText((Split-Path $dialog.SelectedPath -Leaf))
    }
})
$extensionChooser.Add_Click({
    $items = @('.jpg','.jpeg','.png','.gif','.webp','.mp4','.mkv','.avi','.mov','.wmv','.webm','.m4v','.dll','.tmp','.log')
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = 'Choose extensions to exclude'
    $dialog.Size = New-Object System.Drawing.Size(300, 430)
    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.Dock = 'Top'; $list.Height = 320
    [void]$list.Items.AddRange($items)
    $dialog.Controls.Add($list)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'Apply'; $ok.Dock = 'Bottom'; $ok.DialogResult = 'OK'
    $dialog.Controls.Add($ok); $dialog.AcceptButton = $ok
    if ($dialog.ShowDialog() -eq 'OK') {
        if ($ignoreExt.Text -eq $ignoreExt.Tag) { $ignoreExt.Clear() }
        $ignoreExt.Text = (($list.CheckedItems | ForEach-Object { $_ }) -join ',')
    }
})
$downloads.Add_Click({ $pathBox.Text = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads' })
$usb.Add_Click({
    $drive = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=2" | Select-Object -First 1
    if ($drive) { $pathBox.Text = "$($drive.DeviceID)\" } else { [System.Windows.Forms.MessageBox]::Show('No removable USB drive was found.', 'USB drives', 'OK', 'Information') }
})

$scan.Add_Click({
    $root = $pathBox.Text.Trim()
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        [System.Windows.Forms.MessageBox]::Show('Please choose an existing folder.', 'Folder not found', 'OK', 'Warning')
        return
    }
    $grid.Rows.Clear()
    $script:results = @()
    $script:previewPaths = @{}
    $script:scanPath = $root
    $status.Text = 'Scanning...'
    $form.Refresh()
    try {
        $ignoredFolderNames = @(Get-IgnoredFolders)
        $ignoredExtensions = @(Get-IgnoredExtensions)
        $rootFull = (Get-Item -LiteralPath $root -Force).FullName
        $files = Get-ChildItem -LiteralPath $root -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
            ($ignoredExtensions -notcontains $_.Extension.ToLowerInvariant()) -and
            (-not (Test-IgnoredFolder $_.DirectoryName $rootFull $ignoredFolderNames))
        }
        foreach ($file in $files) {
            $reason = Get-FlagReason ("$($file.DirectoryName) $($file.Name)")
            if ($reason -and (($mediaExtensions -contains $file.Extension.ToLowerInvariant()) -or $file.Extension -eq '')) {
                $item = [PSCustomObject]@{
                    File = $file.Name
                    Location = $file.FullName
                    Type = $file.Extension.ToLowerInvariant()
                    Size = Format-Size $file.Length
                    'Matched terms' = $reason
                }
                $script:results += $item
                [void]$grid.Rows.Add($item.File, $item.Location, $item.Type, $item.Size, 'Unknown', 'N/A', $item.'Matched terms', $null, 'View')
            }
        }
        $status.Text = "Finished. Found $($script:results.Count) possible match(es). Review before taking action."
    } catch {
        $status.Text = "Scan completed with an access warning: $($_.Exception.Message)"
    }
})

$visual.Add_Click({
    $root = $pathBox.Text.Trim()
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        [System.Windows.Forms.MessageBox]::Show('Please choose an existing folder.', 'Folder not found', 'OK', 'Warning')
        return
    }
    $pythonScript = Join-Path $PSScriptRoot 'visual_scan.py'
    if (-not (Test-Path -LiteralPath $pythonScript)) {
        [System.Windows.Forms.MessageBox]::Show('visual_scan.py is missing. Re-copy the scanner folder from the project outputs.', 'Visual scanner unavailable', 'OK', 'Error')
        return
    }
    $bundledPython = Join-Path $PSScriptRoot 'runtime\python.exe'
    $python = if (Test-Path -LiteralPath $bundledPython) { $bundledPython } else { (Get-Command py.exe -ErrorAction SilentlyContinue).Source }
    if (-not $python) {
        [System.Windows.Forms.MessageBox]::Show('Python is required for Visual AI Scan. Run Setup-VisualScan.bat in this folder first.', 'Python not found', 'OK', 'Information')
        return
    }
    $report = Join-Path ([System.IO.Path]::GetTempPath()) ('visual-scan-' + [guid]::NewGuid().ToString() + '.csv')
    $previewDir = Join-Path ([System.IO.Path]::GetTempPath()) ('visual-previews-' + [guid]::NewGuid().ToString())
    $script:previewDirs += $previewDir
    $status.Text = 'Running local Visual AI scan...'
    $form.Refresh()
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $python
    # A trailing backslash before a closing quote escapes that quote on Windows.
    # Double the trailing slash so paths such as D:\ are passed intact.
    $rootArgument = $root
    if ($rootArgument.EndsWith('\')) { $rootArgument += '\' }
    # "-3" is an option of the py.exe launcher; the bundled python.exe rejects it.
    $launcherArgument = if ($python -eq $bundledPython) { '' } else { '-3 ' }
    $psi.Arguments = "$launcherArgument`"$pythonScript`" --root `"$rootArgument`" --output `"$report`" --preview-dir `"$previewDir`""
    $psi.Arguments += " --threshold $([double]$thresholdBox.Value / 100) --samples $([int]$frameCountBox.Value)"
    if ($performanceMode.Checked) { $psi.Arguments += ' --performance' }
    $mediaArg = if ($mediaMode.SelectedIndex -eq 1) { 'images' } elseif ($mediaMode.SelectedIndex -eq 2) { 'videos' } else { 'both' }
    $psi.Arguments += " --media $mediaArg"
    $ignoredFolderNames = @(Get-IgnoredFolders)
    $ignoredExtensions = @(Get-IgnoredExtensions)
    if ($ignoredFolderNames.Count -gt 0) { $psi.Arguments += " `"--ignore-folders=$($ignoredFolderNames -join ',')`"" }
    if ($ignoredExtensions.Count -gt 0) { $psi.Arguments += " `"--ignore-extensions=$($ignoredExtensions -join ',')`"" }
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    [void]$process.Start()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { [System.Windows.Forms.MessageBox]::Show(($stderr.Trim()), 'Visual scan unavailable', 'OK', 'Error'); $status.Text = 'Visual AI scan did not run.'; return }
    $grid.Rows.Clear(); $script:results = @(); $script:previewPaths = @{}; $rowNumber = 0
    foreach ($row in (Import-Csv -LiteralPath $report)) {
        $size = Format-Size ([long]$row.Size)
        $script:results += [PSCustomObject]@{ File=$row.File; Location=$row.Location; Type=$row.Type; Size=$size; 'Matched terms'="$($row.Confidence) - $($row.Reason)" }
        [void]$grid.Rows.Add($row.File, $row.Location, $row.Type, $size, $row.Quality, $row.Confidence, "$($row.Confidence) - $($row.Reason)", $null, 'View')
        $script:previewPaths[$rowNumber] = @($row.Preview -split '\|' | Where-Object { $_ })
        if ($script:previewPaths[$rowNumber].Count -gt 0 -and (Test-Path -LiteralPath $script:previewPaths[$rowNumber][0])) { $grid.Rows[$rowNumber].Cells['Thumbnail'].Value = New-BlurredImage $script:previewPaths[$rowNumber][0] }
        $rowNumber++
    }
    Remove-Item -LiteralPath $report -Force -ErrorAction SilentlyContinue
    $status.Text = "Visual AI scan finished. Found $($script:results.Count) possible match(es). Review before taking action."
    $infoFile = "$report.info.json"
    if (Test-Path -LiteralPath $infoFile) {
        $info = Get-Content -LiteralPath $infoFile -Raw | ConvertFrom-Json
        $status.Text = "Found $($script:results.Count) possible match(es). AI checks: graphics card $($info.gpu), processor $($info.cpu)."
        if ($info.unreadable -gt 0) { $status.Text += " $($info.unreadable) file(s) could not be read." }
        if ($info.gpu_note) { $status.Text += " $($info.gpu_note)" }
        Remove-Item -LiteralPath $infoFile -Force -ErrorAction SilentlyContinue
    }
})

$form.Add_FormClosed({ Clear-SessionPreviews })

function Show-SelectedPreview {
    if ($grid.SelectedRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Select a result first.', 'No selection', 'OK', 'Information')
        return
    }
    $file = [string]$grid.SelectedRows[0].Cells['Path'].Value
    $previewFiles = @($file)
    $selectedIndex = $grid.SelectedRows[0].Index
    if ($script:previewPaths.ContainsKey($selectedIndex) -and $script:previewPaths[$selectedIndex]) {
        $previewFiles = @($script:previewPaths[$selectedIndex])
    }
    $previewFile = $previewFiles[0]
    $extension = [System.IO.Path]::GetExtension($previewFile).ToLowerInvariant()
    if ($extension -notin @('.jpg','.jpeg','.png','.gif','.bmp','.webp','.jfif','.tif','.tiff','.avif')) {
        [System.Windows.Forms.MessageBox]::Show('No preview frame is available for this result. Use Open selected.', 'Preview unavailable', 'OK', 'Information')
        return
    }
    $previewForm = New-Object System.Windows.Forms.Form
    $previewForm.Text = if ($unblurred.Checked) { 'Strongest matching frames' } else { 'Blurred strongest matching frames' }
    $previewForm.Size = New-Object System.Drawing.Size(720, 720)
    $previewForm.StartPosition = 'CenterScreen'
    $previewForm.BackColor = [System.Drawing.Color]::Black
    if ($unblurred.Checked) {
        $main = New-Object System.Windows.Forms.PictureBox
        $main.Dock = 'Top'
        $main.Height = 480
        $main.SizeMode = 'Zoom'
        $main.BackColor = [System.Drawing.Color]::Black
        $main.Image = Read-PreviewImage $previewFiles[0]
        $previewForm.Controls.Add($main)
        $slider = New-Object System.Windows.Forms.TrackBar
        $slider.Dock = 'Bottom'
        $slider.Minimum = 0
        $slider.Maximum = 1000
        $slider.TickFrequency = 1
        $previewForm.Controls.Add($slider)
        $panel = New-Object System.Windows.Forms.FlowLayoutPanel
        $panel.Dock = 'Bottom'
        $panel.Height = 125
        $panel.AutoScroll = $true
        $panel.WrapContents = $false
        $panel.FlowDirection = [System.Windows.Forms.FlowDirection]::LeftToRight
        $panel.BackColor = [System.Drawing.Color]::Black
        $frameIndex = 0
        foreach ($frame in $previewFiles | Select-Object -First 1000) {
            if (Test-Path -LiteralPath $frame) {
                $picture = New-Object System.Windows.Forms.PictureBox
                $picture.Size = New-Object System.Drawing.Size(140, 90)
                $picture.SizeMode = 'Zoom'
                $picture.Margin = New-Object System.Windows.Forms.Padding(5)
                $picture.Image = Read-PreviewImage $frame
                $picture.Tag = $frameIndex
                $picture.Add_MouseEnter({ param($sender, $event); if ($previewFiles.Count -gt 1) { $slider.Value = [int](1000 * $sender.Tag / ($previewFiles.Count - 1)) } })
                $panel.Controls.Add($picture)
                $frameIndex++
            }
        }
        $slider.Add_ValueChanged({ $frames = @($previewFiles | Select-Object -First 1000); $index = [int][Math]::Round(($slider.Value / 1000) * ($frames.Count - 1)); $chosen = $frames[$index]; if (Test-Path -LiteralPath $chosen) { $main.Image = Read-PreviewImage $chosen } })
        $previewForm.Controls.Add($panel)
    } else {
        $message = New-Object System.Windows.Forms.Label
        $message.Text = "Preview hidden by default.`r`n`r`nUse the checkbox below to reveal the strongest-frame gallery."
        $message.ForeColor = [System.Drawing.Color]::White
        $message.TextAlign = 'MiddleCenter'
        $message.Dock = 'Fill'
        $message.Font = New-Object System.Drawing.Font('Segoe UI', 14)
        $previewForm.Controls.Add($message)
        $previewToggle = New-Object System.Windows.Forms.CheckBox
        $previewToggle.Text = 'Show unblurred preview'
        $previewToggle.ForeColor = [System.Drawing.Color]::White
        $previewToggle.BackColor = [System.Drawing.Color]::Black
        $previewToggle.Dock = 'Bottom'
        $previewToggle.Height = 42
        $previewToggle.Padding = New-Object System.Windows.Forms.Padding(250, 0, 0, 0)
        $previewToggle.Add_CheckedChanged({ if ($previewToggle.Checked) { $unblurred.Checked = $true; $previewForm.Close(); Show-SelectedPreview } })
        $previewForm.Controls.Add($previewToggle)
        $previewToggle.BringToFront()
    }
    [void]$previewForm.ShowDialog()
}

$preview.Add_Click({ Show-SelectedPreview })

$grid.Add_CellContentClick({
    param($sender, $event)
    if ($event.RowIndex -lt 0 -or $event.ColumnIndex -lt 0) { return }
    if ($grid.Columns[$event.ColumnIndex].Name -ne 'Eye') { return }
    $index = $event.RowIndex
    if (-not $script:previewPaths.ContainsKey($index)) { return }
    $frames = @($script:previewPaths[$index])
    if ($frames.Count -eq 0 -or -not (Test-Path -LiteralPath $frames[0])) { return }
    $firstCell = $grid.Rows[$index].Cells['Thumbnail']
    if ($firstCell.Tag -eq 'revealed') {
        $grid.Rows[$index].Cells['Thumbnail'].Value = New-BlurredImage $frames[0]
        $grid.Rows[$index].Cells['Thumbnail'].Tag = 'blurred'
        $grid.Rows[$index].Cells['Eye'].Value = 'View'
    } else {
        $grid.Rows[$index].Cells['Thumbnail'].Value = Read-PreviewImage $frames[0]
        $grid.Rows[$index].Cells['Thumbnail'].Tag = 'revealed'
        $grid.Rows[$index].Cells['Eye'].Value = 'Hide'
    }
})

$open.Add_Click({
    if ($grid.SelectedRows.Count -eq 0) { return }
    Start-Process -FilePath $grid.SelectedRows[0].Cells['Path'].Value
})

$reveal.Add_Click({
    if ($grid.SelectedRows.Count -eq 0) { return }
    $file = [string]$grid.SelectedRows[0].Cells['Path'].Value
    Start-Process explorer.exe -ArgumentList "/select,`"$file`""
})

function Export-PasswordProtectedReport {
    if ($script:results.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Run a scan first.', 'Nothing to export', 'OK', 'Information')
        return
    }
    $passwordForm = New-Object System.Windows.Forms.Form
    $passwordForm.Text = 'Protect report'
    $passwordForm.Size = New-Object System.Drawing.Size(420, 155)
    $passwordForm.StartPosition = 'CenterScreen'
    $label = New-Object System.Windows.Forms.Label
    $label.Text = 'Enter a password for this report:'
    $label.Location = New-Object System.Drawing.Point(18, 18)
    $label.AutoSize = $true
    $passwordForm.Controls.Add($label)
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point(18, 45)
    $box.Size = New-Object System.Drawing.Size(365, 25)
    $box.UseSystemPasswordChar = $true
    $passwordForm.Controls.Add($box)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'Continue'
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(220, 82)
    $passwordForm.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = 'Cancel'
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(305, 82)
    $passwordForm.Controls.Add($cancel)
    $passwordForm.AcceptButton = $ok
    if ($passwordForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK -or [string]::IsNullOrEmpty($box.Text)) { return }

    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.Filter = 'Protected reports and bundles (*.secure-report;*.secure-bundle)|*.secure-report;*.secure-bundle'
    $dialog.FileName = 'content-scan-report.secure-report'
    if ($dialog.ShowDialog() -ne 'OK') { return }
    $plain = [Text.Encoding]::UTF8.GetBytes(($script:results | ConvertTo-Csv -NoTypeInformation | Out-String))
    $salt = New-Object byte[] 16
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($salt)
    $derive = New-Object Security.Cryptography.Rfc2898DeriveBytes($box.Text, $salt, 100000)
    $aes = [Security.Cryptography.Aes]::Create()
    $aes.Key = $derive.GetBytes(32)
    $aes.GenerateIV()
    $encryptor = $aes.CreateEncryptor()
    $cipher = $encryptor.TransformFinalBlock($plain, 0, $plain.Length)
    $payload = [PSCustomObject]@{ Salt=[Convert]::ToBase64String($salt); IV=[Convert]::ToBase64String($aes.IV); Data=[Convert]::ToBase64String($cipher) }
    $payload | ConvertTo-Json | Set-Content -LiteralPath $dialog.FileName -Encoding UTF8
    [System.Windows.Forms.MessageBox]::Show('Encrypted report saved. You will need the same password to open it.', 'Export complete', 'OK', 'Information')
}

$export.Add_Click({
    Export-PasswordProtectedReport
})

$openReport = New-Object System.Windows.Forms.Button
$openReport.Text = 'Open report'
$openReport.Location = New-Object System.Drawing.Point(930, 615)
$openReport.Size = New-Object System.Drawing.Size(120, 32)
$openReport.Anchor = 'Bottom,Right'
$form.Controls.Add($openReport)

$openReport.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = 'Protected reports and bundles (*.secure-report;*.secure-bundle)|*.secure-report;*.secure-bundle|All files (*.*)|*.*'
    $dialog.CheckFileExists = $true
    if ($dialog.ShowDialog() -ne 'OK') { return }
    $password = New-Object System.Windows.Forms.Form
    $password.Text = 'Open protected report'
    $password.Size = New-Object System.Drawing.Size(420, 155)
    $password.StartPosition = 'CenterScreen'
    $label = New-Object System.Windows.Forms.Label
    $label.Text = 'Enter the report password:'
    $label.Location = New-Object System.Drawing.Point(18, 18)
    $label.AutoSize = $true
    $password.Controls.Add($label)
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point(18, 45)
    $box.Size = New-Object System.Drawing.Size(365, 25)
    $box.UseSystemPasswordChar = $true
    $password.Controls.Add($box)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'Open'
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(220, 82)
    $password.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = 'Cancel'
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object System.Drawing.Point(305, 82)
    $password.Controls.Add($cancel)
    $password.AcceptButton = $ok
    if ($password.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    try {
        $payload = Get-Content -LiteralPath $dialog.FileName -Raw | ConvertFrom-Json
        $salt = [Convert]::FromBase64String($payload.Salt)
        $iv = [Convert]::FromBase64String($payload.IV)
        $cipher = [Convert]::FromBase64String($payload.Data)
        $derive = New-Object Security.Cryptography.Rfc2898DeriveBytes($box.Text, $salt, 100000)
        $aes = [Security.Cryptography.Aes]::Create()
        $aes.Key = $derive.GetBytes(32)
        $aes.IV = $iv
        $decryptor = $aes.CreateDecryptor()
        $plain = $decryptor.TransformFinalBlock($cipher, 0, $cipher.Length)
        if ($dialog.FileName.ToLowerInvariant().EndsWith('.secure-bundle')) {
            $tempZip = Join-Path ([System.IO.Path]::GetTempPath()) ('opened-bundle-' + [guid]::NewGuid().ToString() + '.zip')
            [IO.File]::WriteAllBytes($tempZip, $plain)
            $reportFolder = Join-Path ([Environment]::GetFolderPath('Desktop')) ('Opened Scan Report ' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
            New-Item -ItemType Directory -Path $reportFolder -Force | Out-Null
            Expand-Archive -LiteralPath $tempZip -DestinationPath $reportFolder -Force
            Remove-Item -LiteralPath $tempZip -Force
            Start-Process explorer.exe -ArgumentList "`"$reportFolder`""
            return
        }
        $tempReport = Join-Path ([System.IO.Path]::GetTempPath()) ('opened-report-' + [guid]::NewGuid().ToString() + '.csv')
        [Text.Encoding]::UTF8.GetString($plain) | Set-Content -LiteralPath $tempReport -Encoding UTF8
        Start-Process -FilePath $tempReport
    } catch {
        [System.Windows.Forms.MessageBox]::Show('The password is incorrect or the report is damaged.', 'Cannot open report', 'OK', 'Error')
    }
})

$bundle = New-Object System.Windows.Forms.Button
$bundle.Text = 'Export + thumbnails'
$bundle.Location = New-Object System.Drawing.Point(790, 615)
$bundle.Size = New-Object System.Drawing.Size(130, 32)
$bundle.Anchor = 'Bottom,Right'
$form.Controls.Add($bundle)
$bundle.Add_Click({
    if ($script:results.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('Run a scan first.','Nothing to export','OK','Information'); return }
    $exportResults = $script:results
    $exportIndexes = 0..($script:results.Count - 1)
    if ($exportSelectedOnly.Checked) {
        if ($grid.SelectedRows.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('Select one or more result rows first.','Nothing selected','OK','Information'); return }
        $exportIndexes = @($grid.SelectedRows | ForEach-Object { $_.Index } | Sort-Object)
        $exportResults = @($exportIndexes | ForEach-Object { $script:results[$_] })
    }
    $passwordForm = New-Object System.Windows.Forms.Form
    $passwordForm.Text = 'Protect bundle'
    $passwordForm.Size = New-Object System.Drawing.Size(420, 155)
    $passwordForm.StartPosition = 'CenterScreen'
    $label = New-Object System.Windows.Forms.Label
    $label.Text = 'Enter a password for the report and thumbnails:'
    $label.Location = New-Object System.Drawing.Point(18, 18); $label.AutoSize = $true
    $passwordForm.Controls.Add($label)
    $passwordBox = New-Object System.Windows.Forms.TextBox
    $passwordBox.Location = New-Object System.Drawing.Point(18, 45); $passwordBox.Size = New-Object System.Drawing.Size(365, 25)
    $passwordBox.UseSystemPasswordChar = $true; $passwordForm.Controls.Add($passwordBox)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'Continue'; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $ok.Location = New-Object System.Drawing.Point(220, 82); $passwordForm.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = 'Cancel'; $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $cancel.Location = New-Object System.Drawing.Point(305, 82); $passwordForm.Controls.Add($cancel)
    $passwordForm.AcceptButton = $ok
    if ($passwordForm.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK -or [string]::IsNullOrEmpty($passwordBox.Text)) { return }
    $save = New-Object System.Windows.Forms.SaveFileDialog
    $save.Filter = 'Protected bundles (*.secure-bundle)|*.secure-bundle'
    $save.FileName = 'content-scan-with-thumbnails.secure-bundle'
    if ($save.ShowDialog() -ne 'OK') { return }
    $work = Join-Path ([IO.Path]::GetTempPath()) ('scan-export-' + [guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path (Join-Path $work 'thumbnails') -Force | Out-Null
    $exportResults | Export-Csv -LiteralPath (Join-Path $work 'report.csv') -NoTypeInformation -Encoding UTF8
    $number = 0
    foreach ($index in $exportIndexes) {
        $paths = $script:previewPaths[$index]
        foreach ($path in @($paths)) {
            if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination (Join-Path $work ('thumbnails\frame-' + $number + '.jpg')) -Force; $number++ }
        }
    }
    $zip = Join-Path ([IO.Path]::GetTempPath()) ('scan-' + [guid]::NewGuid().ToString() + '.zip')
    Compress-Archive -Path (Join-Path $work '*') -DestinationPath $zip
    $plain = [IO.File]::ReadAllBytes($zip)
    $salt = New-Object byte[] 16; $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($salt)
    $derive = New-Object Security.Cryptography.Rfc2898DeriveBytes($passwordBox.Text, $salt, 100000)
    $aes = [Security.Cryptography.Aes]::Create(); $aes.Key = $derive.GetBytes(32); $aes.GenerateIV()
    $encryptor = $aes.CreateEncryptor(); $cipher = $encryptor.TransformFinalBlock($plain, 0, $plain.Length)
    [PSCustomObject]@{ Salt=[Convert]::ToBase64String($salt); IV=[Convert]::ToBase64String($aes.IV); Data=[Convert]::ToBase64String($cipher) } | ConvertTo-Json | Set-Content -LiteralPath $save.FileName -Encoding UTF8
    Remove-Item -LiteralPath $zip -Force
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    [System.Windows.Forms.MessageBox]::Show('Report and thumbnails exported.', 'Export complete', 'OK', 'Information')
})

[void]$form.ShowDialog()
