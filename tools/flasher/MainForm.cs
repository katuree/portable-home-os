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
                        txtTailscaleKey, txtWiFiName, txtWiFiPass, txtTrueNASAddress, txtTrueNASKey,
                        txtRDPDomain, txtImagePath;
        private ComboBox cboUSBDrive;
        private Button btnFlash, btnUpdateSettings, btnRefresh, btnBrowseImage, btnVHDTest;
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

            // Image File Selection
            var lblImage = new Label { Text = "Image File:", Location = new Point(20, yPos), Width = labelWidth };
            txtImagePath = new TextBox { Location = new Point(20 + labelWidth, yPos), Width = fieldWidth - 80 };
            btnBrowseImage = new Button { Text = "Browse...", Location = new Point(20 + labelWidth + fieldWidth - 75, yPos), Width = 75 };
            btnBrowseImage.Click += BtnBrowseImage_Click;
            this.Controls.AddRange(new Control[] { lblImage, txtImagePath, btnBrowseImage });
            yPos += 35;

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
            
            var lblDomain = new Label { Text = "RDP Domain (Optional):", Location = new Point(10, 175), Width = labelWidth };
            txtRDPDomain = new TextBox { Location = new Point(10 + labelWidth, 175), Width = fieldWidth };
            
            grpHomePC.Controls.AddRange(new Control[] { lblAddress, txtHomePCAddress, lblPort, txtRDPort, 
                                                        lblMAC, txtMAC, lblUser, txtRDPUser, lblPass, txtRDPPass,
                                                        lblDomain, txtRDPDomain });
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
            btnVHDTest = new Button { Text = "VHD Test (Debug)", Location = new Point(340, yPos), Width = 150, Height = 40, Visible = true };
            btnFlash.Click += BtnFlash_Click;
            btnUpdateSettings.Click += BtnUpdateSettings_Click;
            btnVHDTest.Click += BtnVHDTest_Click;
            this.Controls.AddRange(new Control[] { btnFlash, btnUpdateSettings, btnVHDTest });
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
                // Use MSFT_Disk from Storage WMI provider to find USB disks
                // MSFT_Disk has IsBoot, IsSystem, IsReadOnly, BusType properties
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    "root\\Microsoft\\Windows\\Storage",
                    "SELECT * FROM MSFT_Disk WHERE BusType=7"); // BusType=7 is USB
                
                foreach (ManagementObject disk in searcher.Get())
                {
                    string deviceId = disk["DeviceID"]?.ToString();
                    string friendlyName = disk["FriendlyName"]?.ToString()?.Trim() ?? "Unknown";
                    long size = Convert.ToInt64(disk["Size"] ?? 0L);
                    string sizeGB = (size / (1024.0 * 1024.0 * 1024.0)).ToString("F2");
                    
                    // Check IsBoot and IsSystem flags on MSFT_Disk
                    bool isBoot = disk["IsBoot"] != null && Convert.ToBoolean(disk["IsBoot"]);
                    bool isSystem = disk["IsSystem"] != null && Convert.ToBoolean(disk["IsSystem"]);
                    
                    if (isBoot || isSystem)
                    {
                        continue; // Skip boot/system disks
                    }
                    
                    string display = $"{friendlyName} ({sizeGB} GB) - {deviceId}";
                    cboUSBDrive.Items.Add(display);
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
            // Query MSFT_Disk for this device. Returns true (unsafe) if query fails.
            try
            {
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    "root\\Microsoft\\Windows\\Storage",
                    $"SELECT * FROM MSFT_Disk WHERE DeviceID='{deviceId}'");
                
                bool found = false;
                foreach (ManagementObject disk in searcher.Get())
                {
                    found = true;
                    
                    // Must be a USB bus type (BusType=7)
                    ushort busType = Convert.ToUInt16(disk["BusType"]);
                    if (busType != 7)
                    {
                        return true; // Not USB — refuse
                    }
                    
                    // Check IsBoot and IsSystem flags
                    bool isBoot = disk["IsBoot"] != null && Convert.ToBoolean(disk["IsBoot"]);
                    bool isSystem = disk["IsSystem"] != null && Convert.ToBoolean(disk["IsSystem"]);
                    
                    if (isBoot || isSystem)
                    {
                        return true; // Boot or system disk — refuse
                    }
                }
                
                if (!found)
                {
                    return true; // Disk not found in MSFT_Disk — refuse (fail-safe)
                }
                
                return false;
            }
            catch (Exception ex)
            {
                // If we can't determine, assume unsafe
                Console.WriteLine($"IsBootDisk query failed for {deviceId}: {ex.Message}");
                return true;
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

        private void BtnBrowseImage_Click(object sender, EventArgs e)
        {
            using (OpenFileDialog ofd = new OpenFileDialog())
            {
                ofd.Filter = "Disk Images (*.img)|*.img|All Files (*.*)|*.*";
                ofd.Title = "Select Home OS Image File";
                
                if (ofd.ShowDialog() == DialogResult.OK)
                {
                    txtImagePath.Text = ofd.FileName;
                }
            }
        }

        private void BtnVHDTest_Click(object sender, EventArgs e)
        {
            // Debug-only: test flashing to a VHD file instead of physical disk
            // This allows testing without physical hardware
            using (SaveFileDialog sfd = new SaveFileDialog())
            {
                sfd.Filter = "VHD Files (*.vhd)|*.vhd|VHDX Files (*.vhdx)|*.vhdx";
                sfd.Title = "Select VHD File for Test Flash";
                
                if (sfd.ShowDialog() == DialogResult.OK)
                {
                    lblStatus.Text = $"VHD Test: Writing to {Path.GetFileName(sfd.FileName)}...";
                    // For now, just show that the button works
                    MessageBox.Show("VHD test mode: This would write to " + sfd.FileName, 
                                  "VHD Test", MessageBoxButtons.OK, MessageBoxIcon.Information);
                }
            }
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
                RDPDomain = txtRDPDomain.Text,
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
                    worker.ReportProgress(10, "Validating image file...");
                    
                    // Use the user-selected image file (no default!)
                    selectedImagePath = txtImagePath.Text;
                    
                    if (string.IsNullOrWhiteSpace(selectedImagePath))
                    {
                        throw new InvalidOperationException("Please select an image file to flash.");
                    }
                    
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
            // Find the HOMEOS_CFG partition on the selected USB disk only
            // NO fallback to ESP or other drives - only use HOMEOS_CFG on the selected disk
            string configPartition = FindConfigPartitionOnSelectedDisk();
            
            if (string.IsNullOrEmpty(configPartition))
            {
                throw new InvalidOperationException(
                    "Could not find HOMEOS_CFG partition on the selected USB disk.\n" +
                    "The image may not have been properly flashed, or the partition label is incorrect.");
            }
            
            worker.ReportProgress(82, $"Writing config to ROOT of {configPartition}...");
            
            try
            {
                // Write config files to ROOT of HOMEOS_CFG partition (not a subfolder)
                // Write homeos.conf
                WriteHomeOSConf(configPartition, options);
                
                // Write tailscale.key if provided
                if (!string.IsNullOrWhiteSpace(options.TailscaleKey))
                {
                    WriteTailscaleKey(configPartition, options.TailscaleKey);
                }
                
                // Write rdp.creds
                WriteRDPCreds(configPartition, options.RDPUser, options.RDPass, options.RDPDomain);
                
                // Write NetworkManager profile if Wi-Fi provided
                if (!string.IsNullOrWhiteSpace(options.WiFiName) && !string.IsNullOrWhiteSpace(options.WiFiPass))
                {
                    WriteWiFiProfile(configPartition, options.WiFiName, options.WiFiPass);
                }
                
                // Copy TrueNAS key if provided
                if (!string.IsNullOrWhiteSpace(options.TrueNASKey))
                {
                    WriteTrueNASKey(configPartition, options.TrueNASKey);
                }
                
                worker.ReportProgress(88, "Configuration files written successfully");
            }
            catch (Exception ex)
            {
                throw new InvalidOperationException($"Failed to write configuration files: {ex.Message}");
            }
        }

        private string FindConfigPartitionOnSelectedDisk()
        {
            // Find HOMEOS_CFG partition ONLY on the selected USB disk
            // NO fallback to ESP, drive letters, or any other volume
            try
            {
                // Extract physical drive number from selected USB drive
                string selectedDrive = cboUSBDrive.SelectedItem.ToString();
                int driveNumber = ExtractDriveNumber(selectedDrive);
                
                if (driveNumber < 0)
                {
                    return null;
                }
                
                // Query partitions on this specific physical disk
                // Use Win32_DiskPartition to find partitions on this disk
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    $"SELECT * FROM Win32_DiskPartition WHERE DiskIndex={driveNumber}");
                
                foreach (ManagementObject partition in searcher.Get())
                {
                    // Get the disk partition's associated logical disk
                    string partitionDeviceID = partition["DeviceID"]?.ToString();
                    if (string.IsNullOrEmpty(partitionDeviceID))
                        continue;
                    
                    // Query for logical disk associated with this partition
                    ManagementObjectSearcher diskSearcher = new ManagementObjectSearcher(
                        $"ASSOCIATORS OF {{Win32_DiskPartition.DeviceID='{partitionDeviceID}'}} WHERE AssocClass=Win32_DiskDriveToDiskPartition");
                    
                    foreach (ManagementObject disk in diskSearcher.Get())
                    {
                        string diskDeviceID = disk["DeviceID"]?.ToString();
                        if (string.IsNullOrEmpty(diskDeviceID))
                            continue;
                        
                        // Now find the logical disk (volume) for this partition
                        ManagementObjectSearcher volumeSearcher = new ManagementObjectSearcher(
                            $"ASSOCIATORS OF {{Win32_DiskDrive.DeviceID='{diskDeviceID}'}} WHERE AssocClass=Win32_DiskDriveToDiskPartition");
                        
                        foreach (ManagementObject vol in volumeSearcher.Get())
                        {
                            // Check if this is the HOMEOS_CFG partition
                            string volumeName = vol["Name"]?.ToString();
                            if (volumeName == "HOMEOS_CFG")
                            {
                                // Get the drive letter for this volume
                                string driveLetter = vol["DeviceID"]?.ToString();
                                if (!string.IsNullOrEmpty(driveLetter) && Directory.Exists(driveLetter))
                                {
                                    return driveLetter;
                                }
                            }
                        }
                    }
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"FindConfigPartitionOnSelectedDisk error: {ex.Message}");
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

        private void WriteRDPCreds(string configDir, string user, string pass, string domain)
        {
            string credsPath = Path.Combine(configDir, "rdp.creds");
            StringBuilder creds = new StringBuilder();
            creds.AppendLine($"RDP_USER={user}");
            creds.AppendLine($"RDP_PASS={pass}");
            
            // Write RDP_DOMAIN if provided (prevents FreeRDP from prompting)
            if (!string.IsNullOrWhiteSpace(domain))
            {
                creds.AppendLine($"RDP_DOMAIN={domain}");
            }
            
            File.WriteAllText(credsPath, creds.ToString().Replace("\r\n", "\n"), 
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
            // Double-check using MSFT_Disk that this drive is USB and not boot/system
            try
            {
                ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    "root\\Microsoft\\Windows\\Storage",
                    $"SELECT * FROM MSFT_Disk WHERE Number={driveNumber}");
                
                bool found = false;
                foreach (ManagementObject disk in searcher.Get())
                {
                    found = true;
                    
                    // Must be USB bus type (BusType=7)
                    ushort busType = Convert.ToUInt16(disk["BusType"]);
                    if (busType != 7)
                    {
                        return false; // Not USB — refuse
                    }
                    
                    // Check IsBoot and IsSystem flags
                    bool isBoot = disk["IsBoot"] != null && Convert.ToBoolean(disk["IsBoot"]);
                    bool isSystem = disk["IsSystem"] != null && Convert.ToBoolean(disk["IsSystem"]);
                    
                    if (isBoot || isSystem)
                    {
                        return false; // Boot/system disk — refuse
                    }
                }
                
                if (!found)
                {
                    return false; // Disk not found — refuse (fail-safe)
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
            public string RDPDomain { get; set; }
            public string TailscaleKey { get; set; }
            public string WiFiName { get; set; }
            public string WiFiPass { get; set; }
            public string TrueNASAddress { get; set; }
            public string TrueNASKey { get; set; }
        }
    }
}