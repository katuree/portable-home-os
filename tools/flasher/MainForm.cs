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
            // Check if this disk contains the system/boot partition
            try
            {
                ManagementObjectSearcher partitionSearcher = new ManagementObjectSearcher(
                    $"ASSOCIATORS OF {{Win32_DiskDrive.DeviceID='{deviceId}'}} WHERE AssocClass = Win32_DiskDriveToDiskPartition");
                
                foreach (ManagementObject partition in partitionSearcher.Get())
                {
                    ManagementObjectSearcher logicalDiskSearcher = new ManagementObjectSearcher(
                        $"ASSOCIATORS OF {{Win32_DiskPartition.DeviceID='{partition["DeviceID"]}'}} WHERE AssocClass = Win32_LogicalDiskToPartition");
                    
                    foreach (ManagementObject logicalDisk in logicalDiskSearcher.Get())
                    {
                        if (logicalDisk["SystemName"] != null)
                        {
                            return true; // This disk has a system partition
                        }
                    }
                }
            }
            catch
            {
                // If we can't determine, assume it's not boot disk
            }
            
            return false;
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
                WriteConfigurationFiles(options);

                worker.ReportProgress(100, "Complete!");
                e.Result = "Success";
            }
            catch (Exception ex)
            {
                e.Result = $"Error: {ex.Message}";
            }
        }

        private void WriteConfigurationFiles(FlashOptions options)
        {
            // TODO: Mount the USB drive and write configuration files
            // This is a placeholder - actual implementation would need to:
            // 1. Mount the FAT32 partition
            // 2. Write homeos.conf with the settings
            // 3. Write tailscale.key if provided
            // 4. Write rdp.creds
            // 5. Create NetworkManager profile if Wi-Fi provided
            // 6. Copy TrueNAS key if provided
            
            // For now, we'll just simulate the operation
            throw new NotImplementedException("Configuration file writing not yet implemented");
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
            // TODO: Implement raw disk write
            // This requires:
            // 1. Get the physical drive number from the selected USB drive
            // 2. Open \\.\PHYSICALDRIVE{n} for raw write
            // 3. Write the image file in chunks
            // 4. Verify write completed
            
            throw new NotImplementedException("Raw disk write not yet implemented");
        }

        private void VerifyWrittenImage(string imagePath, BackgroundWorker worker)
        {
            // TODO: Implement read-back verification
            // This requires:
            // 1. Read back the written data from the USB drive
            // 2. Compare SHA-256 hash with original image
            // 3. Report any mismatches
            
            throw new NotImplementedException("Read-back verification not yet implemented");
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