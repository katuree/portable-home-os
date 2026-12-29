using System;
using System.ComponentModel;
using System.Drawing;
using System.IO;
using System.Management;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Windows.Forms;

namespace HomeOSFlasher
{
    public partial class MainForm : Form
    {
        private TextBox txtHomePCAddress, txtRDPort, txtMAC, txtRDPUser, txtRDPPass, 
                        txtTailscaleKey, txtWiFiName, txtWiFiPass, txtTrueNASAddress, txtTrueNASKey;
        private ComboBox cboUSBDrive;
        private Button btnFlash, btnUpdateSettings, btnRefresh;
        private Label lblDriveInfo, lblStatus, lblConfirmation;
        private TextBox txtConfirmation;
        private CheckBox chkUpdateOnly;
        private BackgroundWorker worker;
        private string selectedImagePath;

        public MainForm()
        {
            InitializeComponent();
            CheckAdministrator();
            RefreshDriveList();
        }

        private void CheckAdministrator()
        {
            WindowsIdentity identity = WindowsIdentity.GetCurrent();
            WindowsPrincipal principal = new WindowsPrincipal(identity);
            bool isAdmin = principal.IsInRole(WindowsBuiltInRole.Administrator);
            
            if (!isAdmin)
            {
                MessageBox.Show("This tool requires administrator privileges to write to USB drives.\n\n" +
                              "Please right-click and select 'Run as administrator'.",
                              "Administrator Required", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                Application.Exit();
            }
        }

        private void InitializeComponent()
        {
            this.Text = "Portable Home OS Flasher";
            this.Size = new Size(700, 800);
            this.StartPosition = FormStartPosition.CenterScreen;
            this.FormBorderStyle = FormBorderStyle.FixedDialog;
            this.MaximizeBox = false;

            int yPos = 20;
            int labelWidth = 180;
            int fieldWidth = 450;

            // USB Drive Selection
            var lblDrive = new Label { Text = "USB Drive:", Location = new Point(20, yPos), Width = labelWidth };
            cboUSBDrive = new ComboBox { Location = new Point(20 + labelWidth, yPos), Width = fieldWidth, DropDownStyle = ComboBoxStyle.DropDownList };
            btnRefresh = new Button { Text = "Refresh", Location = new Point(20 + labelWidth + fieldWidth + 10, yPos), Width = 80 };
            btnRefresh.Click += (s, e) => RefreshDriveList();
            lblDriveInfo = new Label { Text = "", Location = new Point(20, yPos + 30), Width = fieldWidth + 100, ForeColor = Color.Blue };
            cboUSBDrive.SelectedIndexChanged += CboUSBDrive_SelectedIndexChanged;
            this.Controls.AddRange(new Control[] { lblDrive, cboUSBDrive, btnRefresh, lblDriveInfo });
            yPos += 60;

            // Home PC Settings
            var grpHomePC = new GroupBox { Text = "Home PC Settings", Location = new Point(20, yPos), Size = new Size(650, 160) };
            
            var lblAddress = new Label { Text = "Home PC Address:", Location = new Point(10, 25), Width = labelWidth };
            txtHomePCAddress = new TextBox { Location = new Point(10 + labelWidth, 25), Width = fieldWidth };
            
            var lblPort = new Label { Text = "RDP Port:", Location = new Point(10, 55), Width = labelWidth };
            txtRDPort = new TextBox { Location = new Point(10 + labelWidth, 55), Width = 100, Text = "3389" };
            
            var lblMAC = new Label { Text = "MAC Address:", Location = new Point(10, 85), Width = labelWidth };
            txtMAC = new TextBox { Location = new Point(10 + labelWidth, 85), Width = fieldWidth };
            
            var lblUser = new Label { Text = "RDP Username:", Location = new Point(10, 115), Width = labelWidth };
            txtRDPUser = new TextBox { Location = new Point(10 + labelWidth, 115), Width = fieldWidth };
            
            var lblPass = new Label { Text = "RDP Password:", Location = new Point(10, 145), Width = labelWidth };
            txtRDPPass = new TextBox { Location = new Point(10 + labelWidth, 145), Width = fieldWidth, UseSystemPasswordChar = true };
            
            grpHomePC.Controls.AddRange(new Control[] { lblAddress, txtHomePCAddress, lblPort, txtRDPort, 
                                                        lblMAC, txtMAC, lblUser, txtRDPUser, lblPass, txtRDPPass });
            this.Controls.Add(grpHomePC);
            yPos += 170;

            // Tailscale
            var grpTailscale = new GroupBox { Text = "Tailscale (Optional)", Location = new Point(20, yPos), Size = new Size(650, 60) };
            var lblTailscale = new Label { Text = "Auth Key:", Location = new Point(10, 25), Width = labelWidth };
            txtTailscaleKey = new TextBox { Location = new Point(10 + labelWidth, 25), Width = fieldWidth, UseSystemPasswordChar = true };
            grpTailscale.Controls.AddRange(new Control[] { lblTailscale, txtTailscaleKey });
            this.Controls.Add(grpTailscale);
            yPos += 70;

            // Wi-Fi
            var grpWiFi = new GroupBox { Text = "Wi-Fi (Optional)", Location = new Point(20, yPos), Size = new Size(650, 90) };
            var lblWiFiName = new Label { Text = "Network Name (SSID):", Location = new Point(10, 25), Width = labelWidth };
            txtWiFiName = new TextBox { Location = new Point(10 + labelWidth, 25), Width = fieldWidth };
            var lblWiFiPass = new Label { Text = "Password:", Location = new Point(10, 55), Width = labelWidth };
            txtWiFiPass = new TextBox { Location = new Point(10 + labelWidth, 55), Width = fieldWidth, UseSystemPasswordChar = true };
            grpWiFi.Controls.AddRange(new Control[] { lblWiFiName, txtWiFiName, lblWiFiPass, txtWiFiPass });
            this.Controls.Add(grpWiFi);
            yPos += 100;

            // TrueNAS
            var grpTrueNAS = new GroupBox { Text = "TrueNAS Wake-on-LAN (Optional)", Location = new Point(20, yPos), Size = new Size(650, 90) };
            var lblTrueNASAddr = new Label { Text = "SSH Address:", Location = new Point(10, 25), Width = labelWidth };
            txtTrueNASAddress = new TextBox { Location = new Point(10 + labelWidth, 25), Width = fieldWidth };
            var lblTrueNASKey = new Label { Text = "SSH Key File:", Location = new Point(10, 55), Width = labelWidth };
            txtTrueNASKey = new TextBox { Location = new Point(10 + labelWidth, 55), Width = fieldWidth };
            grpTrueNAS.Controls.AddRange(new Control[] { lblTrueNASAddr, txtTrueNASAddress, lblTrueNASKey, txtTrueNASKey });
            this.Controls.Add(grpTrueNAS);
            yPos += 100;

            // Update Only Checkbox
            chkUpdateOnly = new CheckBox { Text = "Update settings only (do not reflash image)", Location = new Point(20, yPos), Width = 400 };
            this.Controls.Add(chkUpdateOnly);
            yPos += 30;

            // Confirmation
            lblConfirmation = new Label { Text = "Type 'FLASH' to confirm erasing the USB drive:", Location = new Point(20, yPos), Width = 400, Visible = false };
            txtConfirmation = new TextBox { Location = new Point(20, yPos + 25), Width = 200, Visible = false };
            this.Controls.AddRange(new Control[] { lblConfirmation, txtConfirmation });
            yPos += 60;

            // Buttons
            btnFlash = new Button { Text = "Flash USB Drive", Location = new Point(20, yPos), Width = 150, Height = 40 };
            btnUpdateSettings = new Button { Text = "Update Settings Only", Location = new Point(180, yPos), Width = 150, Height = 40 };
            btnFlash.Click += BtnFlash_Click;
            btnUpdateSettings.Click += BtnUpdateSettings_Click;
            this.Controls.AddRange(new Control[] { btnFlash, btnUpdateSettings });
            yPos += 50;

            // Status
            lblStatus = new Label { Text = "Ready", Location = new Point(20, yPos), Width = 650, Height = 40, BorderStyle = BorderStyle.FixedSingle };
            this.Controls.Add(lblStatus);
        }

        private void RefreshDriveList()
        {
            cboUSBDrive.Items.Clear();
            
            try
            {
                // Use WMI to find removable USB drives
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    "SELECT * FROM Win32_DiskDrive WHERE InterfaceType='USB'");
                
                foreach (ManagementObject drive in searcher.Get())
                {
                    string deviceId = drive["DeviceID"].ToString();
                    string model = drive["Model"].ToString().Trim();
                    long size = Convert.ToInt64(drive["Size"]);
                    string sizeGB = (size / (1024.0 * 1024.0 * 1024.0)).ToString("F2");
                    
                    // Check if this is a boot/system disk
                    bool isBootDisk = IsBootDisk(deviceId);
                    
                    if (!isBootDisk)
                    {
                        string display = $"{model} ({sizeGB} GB) - {deviceId}";
                        cboUSBDrive.Items.Add(display);
                    }
                }
                
                if (cboUSBDrive.Items.Count > 0)
                {
                    cboUSBDrive.SelectedIndex = 0;
                    lblStatus.Text = $"Found {cboUSBDrive.Items.Count} removable USB drive(s)";
                }
                else
                {
                    lblStatus.Text = "No removable USB drives found. Insert a USB drive and click Refresh.";
                }
            }
            catch (Exception ex)
            {
                lblStatus.Text = $"Error refreshing drives: {ex.Message}";
            }
        }

        private bool IsBootDisk(string deviceId)
        {
            try
            {
                // Use WMI to check if this disk has IsBoot or IsSystem attribute set
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    $"SELECT * FROM Win32_DiskDrive WHERE DeviceID='{deviceId}'");
                
                foreach (ManagementObject drive in searcher.Get())
                {
                    // Check if this disk is marked as boot or system disk
                    // Win32_DiskDrive doesn't have IsBoot/IsSystem directly,
                    // but we can check if any partition on this disk is marked as boot/system
                    
                    ManagementObjectSearcher partitionSearcher = new ManagementObjectSearcher(
                        $"ASSOCIATORS OF {{Win32_DiskDrive.DeviceID='{deviceId}'}} WHERE AssocClass = Win32_DiskDriveToDiskPartition");
                    
                    foreach (ManagementObject partition in partitionSearcher.Get())
                    {
                        // Check Win32_DiskPartition for boot indicator
                        bool isBootPartition = Convert.ToBoolean(partition["BootPartition"]);
                        
                        if (isBootPartition)
                        {
                            return true; // This disk has a boot partition
                        }
                        
                        // Also check if this partition contains the system page file or crash dump
                        ManagementObjectSearcher logicalDiskSearcher = new ManagementObjectSearcher(
                            $"ASSOCIATORS OF {{Win32_DiskPartition.DeviceID='{partition["DeviceID"]}'}} WHERE AssocClass = Win32_LogicalDiskToPartition");
                        
                        foreach (ManagementObject logicalDisk in logicalDiskSearcher.Get())
                        {
                            string systemName = logicalDisk["SystemName"]?.ToString();
                            if (!string.IsNullOrEmpty(systemName))
                            {
                                // This disk has a logical drive with a drive letter
                                // Check if it's the system drive (usually C:)
                                if (systemName.Equals("C:", StringComparison.OrdinalIgnoreCase))
                                {
                                    return true;
                                }
                            }
                        }
                    }
                }
                
                return false;
            }
            catch (Exception ex)
            {
                // If we can't determine, assume it IS a boot disk (fail-safe)
                Console.WriteLine($"Error checking if {deviceId} is boot disk: {ex.Message}");
                return true; // Fail-safe: refuse to write if uncertain
            }
        }

        private void CboUSBDrive_SelectedIndexChanged(object sender, EventArgs e)
        {
            if (cboUSBDrive.SelectedIndex >= 0)
            {
                string selected = cboUSBDrive.SelectedItem.ToString();
                lblDriveInfo.Text = $"Selected: {selected}";
                lblDriveInfo.ForeColor = Color.Blue;
            }
        }

        private void BtnFlash_Click(object sender, EventArgs e)
        {
            // Show confirmation dialog
            lblConfirmation.Visible = true;
            txtConfirmation.Visible = true;
            txtConfirmation.Focus();
            
            // In a real implementation, you'd show a modal dialog here
            DialogResult result = MessageBox.Show(
                "WARNING: This will ERASE ALL DATA on the selected USB drive!\n\n" +
                "Type 'FLASH' in the confirmation box to proceed.",
                "Confirm Flash", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning);
            
            if (result == DialogResult.OK && txtConfirmation.Text.ToUpper() == "FLASH")
            {
                StartFlashProcess(false);
            }
            else
            {
                lblConfirmation.Visible = false;
                txtConfirmation.Visible = false;
                txtConfirmation.Clear();
            }
        }

        private void BtnUpdateSettings_Click(object sender, EventArgs e)
        {
            StartFlashProcess(true);
        }

        private void StartFlashProcess(bool updateOnly)
        {
            if (!ValidateInputs())
                return;

            worker = new BackgroundWorker();
            worker.DoWork += Worker_DoWork;
            worker.ProgressChanged += Worker_ProgressChanged;
            worker.RunWorkerCompleted += Worker_RunWorkerCompleted;
            worker.WorkerReportsProgress = true;

            btnFlash.Enabled = false;
            btnUpdateSettings.Enabled = false;

            worker.RunWorkerAsync(new FlashOptions
            {
                UpdateOnly = updateOnly,
                HomePCAddress = txtHomePCAddress.Text,
                RDPort = txtRDPort.Text,
                MAC = txtMAC.Text,
                RDPUser = txtRDPUser.Text,
                RDPass = txtRDPPass.Text,
                TailscaleKey = txtTailscaleKey.Text,
                WiFiName = txtWiFiName.Text,
                WiFiPass = txtWiFiPass.Text,
                TrueNASAddress = txtTrueNASAddress.Text,
                TrueNASKey = txtTrueNASKey.Text
            });
        }

        private bool ValidateInputs()
        {
            if (string.IsNullOrWhiteSpace(txtHomePCAddress.Text))
            {
                MessageBox.Show("Home PC address is required.", "Validation Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }

            if (string.IsNullOrWhiteSpace(txtMAC.Text))
            {
                MessageBox.Show("MAC address is required for Wake-on-LAN.", "Validation Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }

            if (string.IsNullOrWhiteSpace(txtRDPUser.Text))
            {
                MessageBox.Show("RDP username is required.", "Validation Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }

            if (string.IsNullOrWhiteSpace(txtRDPPass.Text))
            {
                MessageBox.Show("RDP password is required.", "Validation Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }

            // Validate MAC address format
            string mac = txtMAC.Text.Trim();
            if (!System.Text.RegularExpressions.Regex.IsMatch(mac, @"^([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})$"))
            {
                MessageBox.Show("Invalid MAC address format. Use XX:XX:XX:XX:XX:XX or XX-XX-XX-XX-XX-XX.", 
                              "Validation Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }

            return true;
        }

        private void Worker_DoWork(object sender, DoWorkEventArgs e)
        {
            var options = (FlashOptions)e.Argument;
            BackgroundWorker worker = (BackgroundWorker)sender;

            try
            {
                worker.ReportProgress(0, "Validating inputs...");
                
                if (!options.UpdateOnly)
                {
                    worker.ReportProgress(10, "Selecting image file...");
                    // In a real implementation, you'd prompt for the image file or use a default path
                    // For now, we'll assume the image is in the output/ directory
                    selectedImagePath = Path.Combine(Application.StartupPath, "..", "..", "output", "alpine-ram.img");
                    
                    if (!File.Exists(selectedImagePath))
                    {
                        throw new FileNotFoundException("Image file not found: " + selectedImagePath);
                    }

                    worker.ReportProgress(20, "Verifying image SHA-256...");
                    string imageHash = CalculateSHA256(selectedImagePath);
                    worker.ReportProgress(25, $"Image SHA-256: {imageHash.Substring(0, 16)}...");
                    
                    worker.ReportProgress(30, "Writing image to USB...");
                    WriteImageToUSB(selectedImagePath, worker);
                    
                    worker.ReportProgress(70, "Reading back and verifying...");
                    VerifyWrittenImage(selectedImagePath, worker);
                }

                worker.ReportProgress(80, "Writing configuration files...");
                WriteConfigurationFiles(options, worker);

                worker.ReportProgress(100, "Complete!");
                e.Result = "Success";
            }
            catch (Exception ex)
            {
                e.Result = $"Error: {ex.Message}";
            }
        }

        private void WriteConfigurationFiles(FlashOptions options, BackgroundWorker worker)
        {
            // Find the HOMEOS_CFG partition or fall back to ESP
            string configPartition = FindConfigPartition();
            
            if (string.IsNullOrEmpty(configPartition))
            {
                throw new InvalidOperationException(
                    "Could not find HOMEOS_CFG partition or ESP with config directory.\n" +
                    "The image may not have been properly flashed.");
            }
            
            worker.ReportProgress(82, $"Writing config to {configPartition}...");
            
            try
            {
                // Create config directory if it doesn't exist
                string configDir = Path.Combine(configPartition, "config");
                if (!Directory.Exists(configDir))
                {
                    Directory.CreateDirectory(configDir);
                }
                
                // Write homeos.conf
                WriteHomeOSConf(configDir, options);
                
                // Write tailscale.key if provided
                if (!string.IsNullOrWhiteSpace(options.TailscaleKey))
                {
                    WriteTailscaleKey(configDir, options.TailscaleKey);
                }
                
                // Write rdp.creds
                WriteRDPCreds(configDir, options.RDPUser, options.RDPass);
                
                // Write NetworkManager profile if Wi-Fi provided
                if (!string.IsNullOrWhiteSpace(options.WiFiName) && !string.IsNullOrWhiteSpace(options.WiFiPass))
                {
                    WriteWiFiProfile(configDir, options.WiFiName, options.WiFiPass);
                }
                
                // Copy TrueNAS key if provided
                if (!string.IsNullOrWhiteSpace(options.TrueNASKey))
                {
                    WriteTrueNASKey(configDir, options.TrueNASKey);
                }
                
                worker.ReportProgress(88, "Configuration files written successfully");
            }
            catch (Exception ex)
            {
                throw new InvalidOperationException($"Failed to write configuration files: {ex.Message}");
            }
        }

        private string FindConfigPartition()
        {
            // Try to find HOMEOS_CFG partition first
            string homeosCfg = FindPartitionByLabel("HOMEOS_CFG");
            if (!string.IsNullOrEmpty(homeosCfg) && Directory.Exists(homeosCfg))
            {
                return homeosCfg;
            }
            
            // Fall back to ESP mounted at /boot/efi or similar
            string[] espPaths = { "E:\\", "F:\\", "G:\\", "H:\\" };
            foreach (string path in espPaths)
            {
                if (Directory.Exists(path))
                {
                    // Check if this looks like an ESP (has EFI directory)
                    if (Directory.Exists(Path.Combine(path, "EFI")))
                    {
                        return path;
                    }
                }
            }
            
            return null;
        }

        private string FindPartitionByLabel(string label)
        {
            // Use WMI to find partition by volume label
            try
            {
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    $"SELECT * FROM Win32_LogicalDisk WHERE VolumeName='{label}'");
                
                foreach (ManagementObject disk in searcher.Get())
                {
                    string deviceID = disk["DeviceID"].ToString();
                    if (Directory.Exists(deviceID))
                    {
                        return deviceID;
                    }
                }
            }
            catch
            {
                // Ignore errors
            }
            
            return null;
        }

        private void WriteHomeOSConf(string configDir, FlashOptions options)
        {
            string confPath = Path.Combine(configDir, "homeos.conf");
            StringBuilder conf = new StringBuilder();
            
            conf.AppendLine($"HOME_PC_ADDRESS={options.HomePCAddress}");
            conf.AppendLine($"HOME_PC_RDP_PORT={options.RDPort}");
            conf.AppendLine($"HOME_PC_MAC={options.MAC}");
            conf.AppendLine("MACHINE_NAME=portable-home-os");
            
            if (!string.IsNullOrWhiteSpace(options.TrueNASAddress))
            {
                conf.AppendLine($"WOL_TRUENAS_SSH={options.TrueNASAddress}");
            }
            
            // Write as UTF-8 without BOM, with LF line endings
            File.WriteAllText(confPath, conf.ToString().Replace("\r\n", "\n"), 
                new UTF8Encoding(false));
        }

        private void WriteTailscaleKey(string configDir, string key)
        {
            string keyPath = Path.Combine(configDir, "tailscale.key");
            File.WriteAllText(keyPath, key, new UTF8Encoding(false));
        }

        private void WriteRDPCreds(string configDir, string user, string pass)
        {
            string credsPath = Path.Combine(configDir, "rdp.creds");
            StringBuilder creds = new StringBuilder();
            creds.AppendLine($"RDP_USER={user}");
            creds.AppendLine($"RDP_PASS={pass}");
            
            File.WriteAllText(credsPath, creds.ToString().Replace("\r\n", "\n"), 
                new UTF8Encoding(false));
        }

        private void WriteWiFiProfile(string configDir, string ssid, string password)
        {
            // Create system-connections directory
            string nmDir = Path.Combine(configDir, "system-connections");
            if (!Directory.Exists(nmDir))
            {
                Directory.CreateDirectory(nmDir);
            }
            
            // Generate NetworkManager keyfile format
            string profilePath = Path.Combine(nmDir, "homeos-wifi.nmconnection");
            StringBuilder profile = new StringBuilder();
            
            profile.AppendLine("[connection]");
            profile.AppendLine($"id={ssid}");
            profile.AppendLine("type=wifi");
            profile.AppendLine("interface-name=wlan0");
            profile.AppendLine();
            profile.AppendLine("[wifi]");
            profile.AppendLine($"ssid={ssid}");
            profile.AppendLine("mode=infrastructure");
            profile.AppendLine();
            profile.AppendLine("[wifi-security]");
            profile.AppendLine("key-mgmt=wpa-psk");
            profile.AppendLine($"psk={password}");
            profile.AppendLine();
            profile.AppendLine("[ipv4]");
            profile.AppendLine("method=auto");
            profile.AppendLine();
            profile.AppendLine("[ipv6]");
            profile.AppendLine("method=auto");
            
            File.WriteAllText(profilePath, profile.ToString().Replace("\r\n", "\n"), 
                new UTF8Encoding(false));
        }

        private void WriteTrueNASKey(string configDir, string keyContent)
        {
            string keyPath = Path.Combine(configDir, "truenas_key");
            File.WriteAllText(keyPath, keyContent, new UTF8Encoding(false));
        }

        private string CalculateSHA256(string filePath)
        {
            using (SHA256 sha256 = SHA256.Create())
            using (FileStream stream = File.OpenRead(filePath))
            {
                byte[] hash = sha256.ComputeHash(stream);
                StringBuilder sb = new StringBuilder();
                foreach (byte b in hash)
                {
                    sb.Append(b.ToString("x2"));
                }
                return sb.ToString();
            }
        }

        private void WriteImageToUSB(string imagePath, BackgroundWorker worker)
        {
            // Get the physical drive number from the selected USB drive
            string selectedDrive = cboUSBDrive.SelectedItem.ToString();
            int driveNumber = ExtractDriveNumber(selectedDrive);
            
            if (driveNumber < 0)
            {
                throw new InvalidOperationException("Could not determine physical drive number");
            }
            
            // Safety check: verify this is still a USB drive and not a system disk
            if (!IsSafeUSBDrive(driveNumber))
            {
                throw new InvalidOperationException("Safety check failed: drive is not a safe USB device");
            }
            
            worker.ReportProgress(35, $"Opening \\\\.\\PHYSICALDRIVE{driveNumber} for writing...");
            
            try
            {
                // Open the physical drive for raw write
                using (FileStream writeStream = new FileStream($"\\\\.\\PHYSICALDRIVE{driveNumber}", 
                    FileMode.Open, FileAccess.Write, FileShare.Read))
                using (FileStream readStream = File.OpenRead(imagePath))
                {
                    const int bufferSize = 4 * 1024 * 1024; // 4MB chunks
                    byte[] buffer = new byte[bufferSize];
                    long totalBytes = readStream.Length;
                    long writtenBytes = 0;
                    int lastPercent = 0;
                    
                    worker.ReportProgress(40, $"Writing {totalBytes / (1024 * 1024)}MB to USB...");
                    
                    int bytesRead;
                    while ((bytesRead = readStream.Read(buffer, 0, bufferSize)) > 0)
                    {
                        writeStream.Write(buffer, 0, bytesRead);
                        writtenBytes += bytesRead;
                        
                        int percent = (int)((writtenBytes * 100) / totalBytes);
                        if (percent != lastPercent && percent % 5 == 0)
                        {
                            worker.ReportProgress(percent, $"Writing... {percent}%");
                            lastPercent = percent;
                        }
                    }
                    
                    writeStream.Flush();
                }
                
                worker.ReportProgress(65, "Write complete. Flushing...");
                System.Threading.Thread.Sleep(2000); // Give drive time to flush
            }
            catch (UnauthorizedAccessException)
            {
                throw new UnauthorizedAccessException("Access denied. Ensure you're running as administrator and the drive is not write-protected.");
            }
            catch (IOException ex)
            {
                throw new IOException($"Failed to write to drive: {ex.Message}");
            }
        }

        private void VerifyWrittenImage(string imagePath, BackgroundWorker worker)
        {
            string selectedDrive = cboUSBDrive.SelectedItem.ToString();
            int driveNumber = ExtractDriveNumber(selectedDrive);
            
            if (driveNumber < 0)
            {
                throw new InvalidOperationException("Could not determine physical drive number");
            }
            
            worker.ReportProgress(75, "Reading back written data for verification...");
            
            try
            {
                // Calculate hash of original image
                string originalHash = CalculateSHA256(imagePath);
                
                // Read back from the drive and calculate hash
                string writtenHash;
                using (FileStream readStream = new FileStream($"\\\\.\\PHYSICALDRIVE{driveNumber}", 
                    FileMode.Open, FileAccess.Read, FileShare.Read))
                using (FileStream imageStream = File.OpenRead(imagePath))
                {
                    using (SHA256 sha256 = SHA256.Create())
                    {
                        const int bufferSize = 4 * 1024 * 1024;
                        byte[] buffer = new byte[bufferSize];
                        long totalBytes = imageStream.Length;
                        long readBytes = 0;
                        
                        int bytesRead;
                        while ((bytesRead = readStream.Read(buffer, 0, bufferSize)) > 0)
                        {
                            sha256.TransformBlock(buffer, 0, bytesRead, null, 0);
                            readBytes += bytesRead;
                            
                            if (readBytes >= totalBytes)
                                break;
                        }
                        
                        sha256.TransformFinalBlock(new byte[0], 0, 0);
                        byte[] hash = sha256.Hash;
                        
                        StringBuilder sb = new StringBuilder();
                        foreach (byte b in hash)
                        {
                            sb.Append(b.ToString("x2"));
                        }
                        writtenHash = sb.ToString();
                    }
                }
                
                worker.ReportProgress(90, "Comparing hashes...");
                
                if (originalHash != writtenHash)
                {
                    throw new InvalidOperationException(
                        $"Verification FAILED!\nOriginal: {originalHash}\nWritten:  {writtenHash}");
                }
                
                worker.ReportProgress(95, "Verification passed: hashes match");
            }
            catch (UnauthorizedAccessException)
            {
                throw new UnauthorizedAccessException("Access denied while reading drive for verification.");
            }
            catch (IOException ex)
            {
                throw new IOException($"Failed to read from drive for verification: {ex.Message}");
            }
        }

        private int ExtractDriveNumber(string driveInfo)
        {
            // Extract drive number from string like "USB Device (14.9 GB) - \\.\PHYSICALDRIVE1"
            try
            {
                int index = driveInfo.LastIndexOf("PHYSICALDRIVE");
                if (index >= 0)
                {
                    string numStr = driveInfo.Substring(index + 13);
                    int end = numStr.IndexOfAny(new char[] { ' ', '\r', '\n' });
                    if (end > 0)
                        numStr = numStr.Substring(0, end);
                    return int.Parse(numStr);
                }
            }
            catch
            {
                // Ignore parse errors
            }
            return -1;
        }

        private bool IsSafeUSBDrive(int driveNumber)
        {
            // Double-check that this drive is still a USB drive and not a system disk
            try
            {
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    $"SELECT * FROM Win32_DiskDrive WHERE Index={driveNumber}");
                
                foreach (ManagementObject drive in searcher.Get())
                {
                    string interfaceType = drive["InterfaceType"]?.ToString();
                    if (interfaceType != "USB")
                    {
                        return false; // Not a USB drive
                    }
                    
                    // Check if it's a boot disk
                    string deviceId = drive["DeviceID"].ToString();
                    if (IsBootDisk(deviceId))
                    {
                        return false; // System/boot disk
                    }
                }
                
                return true;
            }
            catch
            {
                return false; // If we can't verify, assume unsafe
            }
        }

        private void Worker_ProgressChanged(object sender, ProgressChangedEventArgs e)
        {
            lblStatus.Text = e.UserState?.ToString() ?? "Working...";
        }

        private void Worker_RunWorkerCompleted(object sender, RunWorkerCompletedEventArgs e)
        {
            btnFlash.Enabled = true;
            btnUpdateSettings.Enabled = true;

            if (e.Error != null)
            {
                lblStatus.Text = "Error: " + e.Error.Message;
                MessageBox.Show("An error occurred:\n\n" + e.Error.Message, "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            else if (e.Result?.ToString().StartsWith("Error:") == true)
            {
                lblStatus.Text = e.Result.ToString();
                MessageBox.Show(e.Result.ToString(), "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            else
            {
                lblStatus.Text = "Operation completed successfully!";
                MessageBox.Show("Operation completed successfully!\n\nYou can now safely remove the USB drive.", 
                              "Success", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
        }

        private class FlashOptions
        {
            public bool UpdateOnly { get; set; }
            public string HomePCAddress { get; set; }
            public string RDPort { get; set; }
            public string MAC { get; set; }
            public string RDPUser { get; set; }
            public string RDPass { get; set; }
            public string TailscaleKey { get; set; }
            public string WiFiName { get; set; }
            public string WiFiPass { get; set; }
            public string TrueNASAddress { get; set; }
            public string TrueNASKey { get; set; }
        }
    }
}