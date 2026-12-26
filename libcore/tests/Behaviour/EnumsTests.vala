using TestSupport;

void test_column_ids_round_trip () {
    string[] names = { "name", "size", "type", "modified" };
    foreach (unowned string name in names) {
        var column = Files.ListModel.ColumnID.from_string (name);
        assert_cmpstr (column.to_string (), CompareOperator.EQ, name);
    }

    assert_cmpint (Files.ListModel.ColumnID.from_string ("bogus"), CompareOperator.EQ, -1);
}

void test_zoom_levels () {
    var previous = 0;
    for (int level = Files.ZoomLevel.SMALLEST; level < Files.ZoomLevel.N_LEVELS; level++) {
        int size = ((Files.ZoomLevel) level).to_icon_size ();
        assert_cmpint (size, CompareOperator.GT, previous);
        previous = size;
    }

    assert_cmpint (Files.ZoomLevel.INVALID.to_icon_size (), CompareOperator.EQ, Files.IconSize.LARGEST);
}

void test_window_state_names () {
    assert_cmpstr (Files.WindowState.NORMAL.to_string (), CompareOperator.EQ, "Marlin.WindowState.NORMAL");
    assert_cmpstr (Files.WindowState.MAXIMIZED.to_string (), CompareOperator.EQ, "Marlin.WindowState.MAXIMIZED");
    assert_cmpstr (Files.WindowState.INVALID.to_string (), CompareOperator.EQ, "Marlin.WindowState.INVALID");
}

void test_undo_labels () {
    var seen = new GenericSet<string> (str_hash, str_equal);
    for (int i = Files.UndoActionType.COPY; i <= Files.UndoActionType.CHANGEGROUP; i++) {
        var type = (Files.UndoActionType) i;
        assert_true (type.to_undo_string ().has_prefix ("Undo "));
        assert_true (type.to_redo_string ().has_prefix ("Redo "));
        // Every action is told apart in the menu
        assert_true (seen.add (type.to_undo_string ()));
        assert_cmpstr (type.to_undo_string ().substring (5), CompareOperator.EQ, type.to_redo_string ().substring (5));
    }
}

void test_delete_without_confirm () {
    assert_true (Files.FileOperations.DeleteJob.can_delete_without_confirm (File.new_for_uri ("trash:///a")));
    assert_true (Files.FileOperations.DeleteJob.can_delete_without_confirm (File.new_for_uri ("burn:///a")));
    assert_false (Files.FileOperations.DeleteJob.can_delete_without_confirm (File.new_for_path ("/tmp/a")));
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    Test.add_func ("/enums/columns", test_column_ids_round_trip);
    Test.add_func ("/enums/zoom", test_zoom_levels);
    Test.add_func ("/enums/window-state", test_window_state_names);
    Test.add_func ("/enums/undo-labels", test_undo_labels);
    Test.add_func ("/enums/delete-without-confirm", test_delete_without_confirm);
    return TestSupport.run ();
}
