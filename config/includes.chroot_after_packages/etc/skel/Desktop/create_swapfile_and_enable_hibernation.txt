Create the file: Use fallocate for ext4/XFS, or dd for other filesystems.
sudo fallocate -l 2G /swapfile
# If fallocate fails, use: sudo dd if=/dev/zero of=/swapfile bs=1G count=2

Set permissions: Restrict access to root only.
sudo chmod 600 /swapfile

Initialize swap: Mark the file as swap space.
sudo mkswap /swapfile

Enable swap: Activate the swap file immediately.
sudo swapon /swapfile

Add the swap file to /etc/fstab:
echo '/swapfile none swap defaults 0 0' | sudo tee -a /etc/fstab



ENABLE HIBERNATION:
Configure Bootloader (GRUB/Systemd-boot) You need the root partition's UUID and the swapfile's physical offset.

Get UUID: findmnt / -o UUID -n
Get Offset: sudo filefrag -v /swapfile | awk '$1=="0:" {print substr($4, 1, length($4)-2)}'

Edit /etc/default/grub and append resume=UUID=<UUID> resume_offset=<OFFSET> to GRUB_CMDLINE_LINUX_DEFAULT,
then run sudo update-grub

Create or edit /etc/initramfs-tools/conf.d/resume with: RESUME=UUID=<UUID> resume_offset=<OFFSET> Then run sudo update-initramfs -c -k all.
