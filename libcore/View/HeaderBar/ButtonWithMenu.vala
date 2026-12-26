/*
 * SPDX-License-Identifier: GPL-3.0
 * SPDX-FileCopyrightText: 2011-2013 Mathijs Henquet
 *                         2023 elementary, Inc. (https://elementary.io)
 *
 * Authored by: Mathijs Henquet <mathijs.henquet@gmail.com>,
 *              ammonkey <am.monkeyd@gmail.com>
 */

/**
 * ButtonWithMenu
 * - support long click / right click with depressed button states
 * - activate a GtkAction if any or popup a menu
 * (used in history navigation buttons)
 */
public class Files.View.Chrome.ButtonWithMenu : Gtk.ToggleButton {
    public signal void slow_press ();

    private Gtk.PopoverMenu popover;

    public MenuModel menu {
        set {
            popover.menu_model = value;
        }
    }

    public ButtonWithMenu (string icon_name) {
        Object (icon_name: icon_name);
    }

    construct {
        popover = new Gtk.PopoverMenu.from_model (null) {
            has_arrow = false,
            halign = Gtk.Align.START
        };
        popover.set_parent (this);
        popover.closed.connect (on_closed);

        // Claimed before the button's own gesture, which would toggle it
        var press_gesture = new Gtk.GestureClick () {
            button = Gdk.BUTTON_PRIMARY,
            propagation_phase = Gtk.PropagationPhase.CAPTURE
        };
        press_gesture.released.connect (on_released);
        add_controller (press_gesture);

        var secondary_click_gesture = new Gtk.GestureClick () {
            button = Gdk.BUTTON_SECONDARY
        };
        secondary_click_gesture.pressed.connect (on_secondary_pressed);
        add_controller (secondary_click_gesture);

        var long_press_gesture = new Gtk.GestureLongPress () {
            propagation_phase = Gtk.PropagationPhase.CAPTURE
        };
        long_press_gesture.pressed.connect (on_long_pressed);
        add_controller (long_press_gesture);
    }

    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        popover.present ();
    }

    public override void dispose () {
        if (popover != null) {
            popover.unparent ();
            popover = null;
        }

        base.dispose ();
    }

    private void on_closed () {
        active = false;
    }

    private void on_released (Gtk.GestureClick gesture, int n_press, double x, double y) {
        if (contains (x, y)) {
            slow_press ();
        }

        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
    }

    private void on_secondary_pressed (Gtk.GestureClick gesture, int n_press, double x, double y) {
        popup_menu ();
        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
    }

    private void on_long_pressed (Gtk.GestureLongPress gesture, double x, double y) {
        popup_menu ();
        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
    }

    private void popup_menu () {
        active = true;
        popover.popup ();
    }
}
