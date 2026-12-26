using TestSupport;

Gdk.Pixbuf solid (bool alpha, uint32 rgba) {
    var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, alpha, 8, 3, 2);
    pixbuf.fill (rgba);
    return pixbuf;
}

/* The channels of the last pixel */
uint8[] last_pixel (Gdk.Pixbuf pixbuf) {
    var offset = (pixbuf.height - 1) * pixbuf.rowstride + (pixbuf.width - 1) * pixbuf.n_channels;
    unowned uint8[] pixels = pixbuf.get_pixels_with_length ();
    var result = new uint8[pixbuf.n_channels];
    for (int i = 0; i < pixbuf.n_channels; i++) {
        result[i] = pixels[offset + i];
    }

    return result;
}

void test_lighten () {
    var out_pixel = last_pixel (PF.PixbufUtils.lighten (solid (true, 0x0050ff80u)));
    assert_cmpint (out_pixel[0], CompareOperator.EQ, 24);
    assert_cmpint (out_pixel[1], CompareOperator.EQ, 0x50 + 24 + (0x50 >> 3));
    assert_cmpint (out_pixel[2], CompareOperator.EQ, 255); // clamped
    assert_cmpint (out_pixel[3], CompareOperator.EQ, 0x80); // alpha untouched
}

void test_darken () {
    var same = last_pixel (PF.PixbufUtils.darken (solid (false, 0xc8643200u), 255, 255));
    assert_cmpint (same[0], CompareOperator.LE, 200);
    assert_cmpint (same[0], CompareOperator.GE, 196);

    // With no saturation the three channels are the same grey
    var grey = last_pixel (PF.PixbufUtils.darken (solid (true, 0xc86432ffu), 0, 255));
    assert_cmpint (grey[0], CompareOperator.EQ, grey[1]);
    assert_cmpint (grey[1], CompareOperator.EQ, grey[2]);
    assert_cmpint (grey[3], CompareOperator.EQ, 255);
}

void test_lucent () {
    var from_opaque = PF.PixbufUtils.lucent (solid (false, 0x0a141e00u), 50);
    assert_true (from_opaque.has_alpha);
    var pixel = last_pixel (from_opaque);
    assert_cmpint (pixel[0], CompareOperator.EQ, 10);
    assert_cmpint (pixel[1], CompareOperator.EQ, 20);
    assert_cmpint (pixel[2], CompareOperator.EQ, 30);
    assert_cmpint (pixel[3], CompareOperator.EQ, 127);

    var from_alpha = last_pixel (PF.PixbufUtils.lucent (solid (true, 0x0a141ec8u), 25));
    assert_cmpint (from_alpha[2], CompareOperator.EQ, 30);
    assert_cmpint (from_alpha[3], CompareOperator.EQ, 50);
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    Test.add_func ("/pixbuf/lighten", test_lighten);
    Test.add_func ("/pixbuf/darken", test_darken);
    Test.add_func ("/pixbuf/lucent", test_lucent);
    return TestSupport.run ();
}
