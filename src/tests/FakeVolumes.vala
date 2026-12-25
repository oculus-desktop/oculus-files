/* Drives, volumes and mounts that exist only in the test, in place of the system's volume monitor */
public class FakeMount : Object, Mount {
    public string name;
    public File root;
    public FakeVolume? volume;
    public bool unmounted_by_app = false;
    public bool ejected_by_app = false;
    public bool ejectable = false;

    public FakeMount (string name, File root) {
        this.name = name;
        this.root = root;
    }

    public File get_root () { return root; }
    public File get_default_location () { return root; }
    public string get_name () { return name; }
    public Icon get_icon () { return new ThemedIcon ("drive-removable-media"); }
    public Icon get_symbolic_icon () { return new ThemedIcon ("drive-removable-media-symbolic"); }
    public string? get_uuid () { return null; }
    public Volume? get_volume () { return volume; }
    public Drive? get_drive () { return volume != null ? volume.drive : null; }
    public bool can_unmount () { return true; }
    public bool can_eject () { return ejectable; }

    private void remove () {
        unowned var monitor = FakeMonitor.instance;
        monitor.mounts.remove (this);
        if (volume != null) {
            volume.mount_ref = null;
        }

        unmounted ();
        monitor.mount_removed (this);
    }

    public async bool unmount (MountUnmountFlags flags, Cancellable? cancellable = null) throws Error {
        return yield unmount_with_operation (flags, null, cancellable);
    }

    public async bool unmount_with_operation (MountUnmountFlags flags, MountOperation? operation,
                                              Cancellable? cancellable = null) throws Error {
        unmounted_by_app = true;
        remove ();
        return true;
    }

    public async bool eject (MountUnmountFlags flags, Cancellable? cancellable = null) throws Error {
        return yield eject_with_operation (flags, null, cancellable);
    }

    public async bool eject_with_operation (MountUnmountFlags flags, MountOperation? operation,
                                            Cancellable? cancellable = null) throws Error {
        ejected_by_app = true;
        remove ();
        return true;
    }

    public async bool remount (MountMountFlags flags, MountOperation? operation,
                               Cancellable? cancellable = null) throws Error {
        return true;
    }

    [CCode (array_length = false, array_null_terminated = true)]
    public async string[] guess_content_type (bool force_rescan, Cancellable? cancellable = null) throws Error {
        return new string[0];
    }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] guess_content_type_sync (bool force_rescan, Cancellable? cancellable = null) throws Error {
        return new string[0];
    }
}

public class FakeVolume : Object, Volume {
    public string name;
    public File target;
    public FakeDrive? drive;
    public FakeMount? mount_ref;
    public uint mounts_asked = 0;

    public FakeVolume (string name, File target, FakeDrive? drive = null) {
        this.name = name;
        this.target = target;
        this.drive = drive;
    }

    public string get_name () { return name; }
    public Icon get_icon () { return new ThemedIcon ("drive-removable-media"); }
    public Icon get_symbolic_icon () { return new ThemedIcon ("drive-removable-media-symbolic"); }
    public string? get_uuid () { return "uuid-" + name; }
    public Drive? get_drive () { return drive; }
    public Mount? get_mount () { return mount_ref; }
    public bool can_mount () { return true; }
    public bool can_eject () { return true; }
    public bool should_automount () { return false; }
    public File? get_activation_root () { return null; }
    public string? get_identifier (string kind) { return null; }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] enumerate_identifiers () { return new string[0]; }

    public async bool mount (MountMountFlags flags, MountOperation? operation,
                             Cancellable? cancellable = null) throws Error {
        mounts_asked++;
        var mounted = new FakeMount (name, target);
        mounted.volume = this;
        mount_ref = mounted;
        FakeMonitor.instance.add_mount (mounted);
        return true;
    }

    public async bool eject (MountUnmountFlags flags, Cancellable? cancellable = null) throws Error {
        return true;
    }

    public async bool eject_with_operation (MountUnmountFlags flags, MountOperation? operation,
                                            Cancellable? cancellable = null) throws Error {
        return true;
    }
}

public class FakeDrive : Object, Drive {
    public string name;
    public string sort_order = "";
    public uint ejections = 0;
    public uint stops = 0;
    public GenericArray<FakeVolume> volumes = new GenericArray<FakeVolume> ();

    public FakeDrive (string name) {
        this.name = name;
    }

    public unowned string? get_sort_key () { return sort_order; }
    public string get_name () { return name; }
    public Icon get_icon () { return new ThemedIcon ("drive-harddisk"); }
    public Icon get_symbolic_icon () { return new ThemedIcon ("drive-harddisk-symbolic"); }
    public bool has_volumes () { return volumes.length > 0; }
    public bool has_media () { return true; }
    public bool can_eject () { return true; }
    public bool can_stop () { return true; }
    public bool can_start () { return false; }
    public bool can_start_degraded () { return false; }
    public bool can_poll_for_media () { return false; }
    public bool is_media_removable () { return true; }
    public bool is_removable () { return true; }
    public bool is_media_check_automatic () { return true; }
    public DriveStartStopType get_start_stop_type () { return DriveStartStopType.SHUTDOWN; }
    public string? get_identifier (string kind) { return null; }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] enumerate_identifiers () { return new string[0]; }

    public List<Volume> get_volumes () {
        var list = new List<Volume> ();
        for (uint i = 0; i < volumes.length; i++) {
            list.append (volumes[i]);
        }

        return list;
    }

    public async bool eject (MountUnmountFlags flags, Cancellable? cancellable = null) throws Error {
        return yield eject_with_operation (flags, null, cancellable);
    }

    public async bool eject_with_operation (MountUnmountFlags flags, MountOperation? operation,
                                            Cancellable? cancellable = null) throws Error {
        ejections++;
        return true;
    }

    public async bool poll_for_media (Cancellable? cancellable = null) throws Error {
        return true;
    }

    public async bool start (DriveStartFlags flags, MountOperation? operation,
                             Cancellable? cancellable = null) throws Error {
        return true;
    }

    public async bool stop (MountUnmountFlags flags, MountOperation? operation,
                            Cancellable? cancellable = null) throws Error {
        stops++;
        return true;
    }
}

public class FakeMonitor : VolumeMonitor {
    public static unowned FakeMonitor instance;

    public GenericArray<FakeDrive> drives = new GenericArray<FakeDrive> ();
    public GenericArray<FakeVolume> volumes = new GenericArray<FakeVolume> ();
    public GenericArray<FakeMount> mounts = new GenericArray<FakeMount> ();

    construct {
        instance = this;
    }

    /* Takes the place of the system's monitor; call before anything asks for it */
    public static VolumeMonitor install () {
        Environment.set_variable ("GIO_USE_VFS", "local", true);
        Environment.set_variable ("GIO_USE_VOLUME_MONITOR", "fake", true);
        unowned var point = IOExtensionPoint.register ("gio-native-volume-monitor");
        point.set_required_type (typeof (VolumeMonitor));
        IOExtensionPoint.implement ("gio-native-volume-monitor", typeof (FakeMonitor), "fake", 1000);
        return VolumeMonitor.get ();
    }

    public override bool is_supported () {
        return true;
    }

    public void add_mount (FakeMount mount) {
        mounts.add (mount);
        mount_added (mount);
    }

    public override List<Mount> get_mounts () {
        var list = new List<Mount> ();
        for (uint i = 0; i < mounts.length; i++) {
            list.append (mounts[i]);
        }

        return list;
    }

    public override List<Volume> get_volumes () {
        var list = new List<Volume> ();
        for (uint i = 0; i < volumes.length; i++) {
            list.append (volumes[i]);
        }

        return list;
    }

    public override List<Drive> get_connected_drives () {
        var list = new List<Drive> ();
        for (uint i = 0; i < drives.length; i++) {
            list.append (drives[i]);
        }

        return list;
    }

    public override Volume? get_volume_for_uuid (string uuid) {
        return null;
    }

    public override Mount? get_mount_for_uuid (string uuid) {
        return null;
    }
}
