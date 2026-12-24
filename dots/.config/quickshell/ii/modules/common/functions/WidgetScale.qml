pragma Singleton
import QtQuick
import Quickshell

/**
 * caelestia4: the desktop widgets (pcwidgets) are drawn larger by a Scale transform (AbstractBackgroundWidget's
 * widgetScale: a preset's canvas on this screen). A transform stretches what an item draws as a texture
 * (native-rendered text, layers, images decoded at their size, a Canvas) instead of drawing it again, so on a 1.5x
 * screen those come out soft. These tell such an item how large it really ends up, to draw at that size.
 * Called from bindings: the ancestors' parent and widgetScale are read, so it follows a reparent or a new scale.
 */
Singleton {
    // Inside a widget drawn larger or smaller than its size (vector text instead of native glyphs then)
    function transformed(item): bool {
        for (let p = item; p; p = p.parent)
            if (p.widgetScale !== undefined)
                return p.widgetScale !== 1;
        return false;
    }

    // Device pixels per logical pixel of `item`: the widget's scale times the screen's devicePixelRatio. A layer's
    // textureSize or an image's sourceSize is its size times this. 0 outside a widget (the caller keeps its own)
    function renderScale(item): real {
        for (let p = item; p; p = p.parent)
            if (p.renderScale !== undefined)
                return p.renderScale;
        return 0;
    }

    // Device pixels per logical pixel of the window `item` is in (1 until it is in one). From the window itself:
    // QsWindow.window is null on a lock surface, and a ShellScreen's ratio is Wayland's whole number (2 on a 1.5x screen)
    function windowRatio(item): real {
        return item?.Window.window?.devicePixelRatio ?? 1;
    }

    // An Image's sourceSize for being drawn `width` x `height`: as many pixels as it covers on the screen, no more.
    // Qt multiplies sourceSize by the window's ratio itself, but only for image:// providers, SVG and PDF; any other
    // picture (a PNG, JPG or GIF file, a web address) is decoded at exactly sourceSize and then stretched. A height of 0
    // leaves it to the picture. An Image with no size of its own takes it from sourceSize: give it one, or it grows
    function sourceSize(image, width: real, height: real): size {
        const ratio = windowRatio(image);
        const k = (renderScale(image) || ratio) / (scaledByQt(image.source) ? ratio : 1);
        // (less a hair, so 42.0000001 is not 43)
        return Qt.size(Math.ceil(width * k - 0.01), Math.ceil(height * k - 0.01));
    }
    // The rule of QQuickPixmap::isScalableImageFormat (Qt 6.12)
    function scaledByQt(source): bool {
        const url = String(source);
        return /^(image:|data:image\/svg)/.test(url) || (!url.startsWith("data:") && /\.(svgz?|pdf)$/.test(url.replace(/[?#].*$/, "")));
    }
}
