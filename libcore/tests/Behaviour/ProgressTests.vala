using TestSupport;

void test_progress_is_reported_and_finishes_once () {
    var manager = PF.Progress.InfoManager.get_instance ();
    var announced = 0;
    manager.new_progress_info.connect (() => announced++);

    var info = new PF.Progress.Info ();
    assert_cmpint (announced, CompareOperator.EQ, 1);
    assert_true (info in manager.get_all_infos ());
    assert_true (info.activity_mode);

    int started = 0, changed = 0, progressed = 0, finished = 0;
    info.started.connect (() => started++);
    info.changed.connect (() => changed++);
    info.progress_changed.connect (() => progressed++);
    info.finished.connect (() => finished++);

    info.start ();
    info.start ();
    wait_until (() => started > 0);
    assert_true (info.is_started);

    info.take_status ("Copying");
    info.take_details ("1 of 2");
    wait_until (() => changed > 0);
    assert_cmpstr (info.status, CompareOperator.EQ, "Copying");
    assert_cmpstr (info.details, CompareOperator.EQ, "1 of 2");

    info.update_progress (5, 10);
    wait_until (() => progressed > 0);
    assert_false (info.activity_mode);
    assert_cmpfloat (info.progress, CompareOperator.EQ, 0.5);
    assert_cmpfloat (info.current, CompareOperator.EQ, 5);
    assert_cmpfloat (info.total, CompareOperator.EQ, 10);

    // Out of range values are clamped, and an unknown total counts as done
    info.update_progress (20, 10);
    assert_cmpfloat (info.progress, CompareOperator.EQ, 1.0);
    info.update_progress (-4, 10);
    assert_cmpfloat (info.progress, CompareOperator.EQ, 0.0);
    info.update_progress (1, 0);
    assert_cmpfloat (info.progress, CompareOperator.EQ, 1.0);

    info.pulse_progress ();
    assert_true (info.activity_mode);
    assert_cmpfloat (info.progress, CompareOperator.EQ, -1.0);

    info.pause ();
    assert_true (info.is_paused);
    info.resume ();
    assert_false (info.is_paused);

    info.cancel ();
    info.finish ();
    assert_true (info.is_cancelled);
    assert_true (info.is_finished);
    wait_until (() => finished > 0);
    spin (150);
    assert_cmpint (finished, CompareOperator.EQ, 1);
    assert_cmpint (started, CompareOperator.EQ, 1);
    assert_false (info in manager.get_all_infos ());
}

void test_format_time () {
    int unit;
    assert_cmpstr (Files.FileUtils.format_time (-3, out unit), CompareOperator.EQ, "0 seconds");
    assert_cmpstr (Files.FileUtils.format_time (1, out unit), CompareOperator.EQ, "1 second");
    assert_cmpstr (Files.FileUtils.format_time (125, out unit), CompareOperator.EQ, "2 minutes");
    assert_cmpint (unit, CompareOperator.EQ, 2);
    assert_cmpstr (Files.FileUtils.format_time (3660, out unit), CompareOperator.EQ, "1 hour, 1 minute");
    assert_cmpstr (Files.FileUtils.format_time (7 * 3600, out unit), CompareOperator.EQ, "approximately 7 hours");
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    Test.add_func ("/progress/info", test_progress_is_reported_and_finishes_once);
    Test.add_func ("/progress/format-time", test_format_time);
    return TestSupport.run ();
}
