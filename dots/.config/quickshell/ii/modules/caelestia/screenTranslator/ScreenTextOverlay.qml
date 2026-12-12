pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Caelestia.Config
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.functions as E4F // caelestia4: keep
import qs.modules.common.models.gCloud // caelestia4: keep
import qs.modules.common.utils as E4U // caelestia4: keep
import qs.modules.common.widgets as E4W // caelestia4: keep
import qs.modules.caelestia.adapters

// caelestia4: end-4's ScreenTextOverlay (modules/ii/screenTranslator) without its own loading / error UI: the
// Caelestia panel (ScreenTranslatorPanel) shows status and errors in screen space from loading / error /
// errorMessage / statusText. Text boxes keep end-4's look (blurred original, translated text in the detected
// colours), with Caelestia rounding and palette fallback.
Item {
    id: root

    property double scaleFactor: 1
    required property string screenshotPath

    readonly property string wikiLink: "https://ii.clsty.link/en/ii-qs/02usage/#setting-it-up" // TODO: write a page for this
    // caelestia4: only used when Caelestia4.Native is missing (the per-paragraph magick | text_color.py fallback)
    readonly property string textColorDetectionScriptPath: Quickshell.shellPath("scripts/images/text-color-venv.sh")

    // caelestia4: Caelestia4.Native's ColourSampler (one decode of the screenshot for every paragraph, no magick or
    // python per box), made at run time so a missing module cannot stop the translator loading. nativeColours is
    // decided once in Component.onCompleted, before any TextItem exists, so a TextItem never switches path.
    property var _colourSamplerHolder: null
    property bool nativeColours: false
    // caelestia4: index-aligned with visionParagraphs: {valid, background, text} from ColourSampler, or [] until it
    // answers. Each request bumps the generation, so an answer for an older screenshot or translation is dropped.
    property var paragraphColours: []
    property int _colourGeneration: 0

    property bool loading: true
    property var visionParagraphs: []
    property list<string> translationKeys: []
    property var translation: ({})

    function translate(s: string): string {
        return translation[s] ?? s;
    }

    property bool error: false
    property string errorMessage: ""
    function showError() {
        error = true;
    }

    Component.onCompleted: {
        try {
            root._colourSamplerHolder = Qt.createQmlObject("import QtQml\nimport Caelestia4.Native\nQtObject { readonly property QtObject sampler: ColourSampler }", root, "ColourSamplerGuard");
        } catch (e) {
            root._colourSamplerHolder = null;
        }
        const sampler = root._colourSamplerHolder?.sampler ?? null;
        root.nativeColours = !!(sampler && sampler.available);
        if (E4.GoogleCloud.tokenReady && E4.GoogleCloud.tokenError) {
            root.showError();
        }
        cloudVision.annotateImage(screenshotPath);
    }

    function reattemptAsNeeded() {
        if (root.visionParagraphs == [] && E4.GoogleCloud.tokenReady && !E4.GoogleCloud.tokenError) {
            root.error = false;
            cloudVision.annotateImage(root.screenshotPath);
        }
    }

    Connections {
        target: E4.GoogleCloud
        function onTokenReadyChanged() {
            root.reattemptAsNeeded();
        }
    }

    // caelestia4: a new screenshot or a new paragraph list makes any answer still on its way stale
    onScreenshotPathChanged: root.resetColours()
    onVisionParagraphsChanged: root.resetColours()

    function resetColours() {
        root._colourGeneration++;
        root.paragraphColours = [];
    }

    // caelestia4: the box to sample for a paragraph, in screenshot pixels. Google Vision leaves out coordinates that
    // are 0, so a missing one counts as 0 (otherwise a paragraph at the left or top edge gives NaN). Same formula as
    // VisionBoundingBoxRect (v0, v1.x - v0.x, v3.y - v0.y) so colours come from the same pixels as before; only rotated
    // text, where that gives no width or height, uses the bounding box of the 4 vertices instead.
    function paragraphRect(paragraph) {
        const vs = paragraph?.boundingBox?.vertices ?? [];
        if (vs.length < 4)
            return { x: 0, y: 0, width: 0, height: 0 };
        const xs = vs.map(v => (v?.x !== undefined ? v.x : 0));
        const ys = vs.map(v => (v?.y !== undefined ? v.y : 0));
        const w = xs[1] - xs[0];
        const h = ys[3] - ys[0];
        if (w > 0 && h > 0)
            return { x: xs[0], y: ys[0], width: w, height: h };
        const minX = Math.min(xs[0], xs[1], xs[2], xs[3]);
        const minY = Math.min(ys[0], ys[1], ys[2], ys[3]);
        return {
            x: minX,
            y: minY,
            width: Math.max(xs[0], xs[1], xs[2], xs[3]) - minX,
            height: Math.max(ys[0], ys[1], ys[2], ys[3]) - minY
        };
    }

    // caelestia4: one ColourSampler call for every paragraph that will show (translated text differs). Hidden ones
    // get an empty rect, which comes back valid:false without being sampled, so results stay index-aligned.
    function sampleColours() {
        if (!root.nativeColours)
            return;
        const sampler = root._colourSamplerHolder?.sampler ?? null;
        if (!sampler)
            return;
        root.resetColours();
        const generation = root._colourGeneration;
        const rects = root.visionParagraphs.map(p => (root.translate(p.text) != p.text ? root.paragraphRect(p) : { x: 0, y: 0, width: 0, height: 0 }));
        sampler.sample(root.screenshotPath, rects, (ok, results) => {
            // the overlay may be gone, or a newer request may have started, by the time this answers
            if (!root || generation !== root._colourGeneration)
                return;
            root.paragraphColours = ok ? results : [];
        });
    }

    readonly property string statusText: {
        if (cloudVision.state == GCloudApi.State.Preparing)
            return E4.Translation.tr("Uploading image");
        else if (cloudVision.state == GCloudApi.State.Processing)
            return E4.Translation.tr("Reading text");
        else if (cloudTrans.state == GCloudApi.State.Preparing)
            return E4.Translation.tr("Getting ready to translate");
        else if (cloudTrans.state == GCloudApi.State.Processing)
            return E4.Translation.tr("Translating");
        return E4.Translation.tr("Preparing");
    }

    GCloudVisionResult {
        id: gcr
    }

    function handleError(msg) {
        if (msg?.length > 0) root.errorMessage = msg;
        else root.errorMessage = E4.Translation.tr("Set your Google Cloud service account key");
        root.showError();
    }

    GCloudVision {
        id: cloudVision
        onError: (msg) => {
            root.handleError(msg);
        }
        onFinished: {
            gcr.initializeWithData(outputData);
            root.visionParagraphs = gcr.coherentParagraphs;
            // print(gcr.coherentParagraphs)
            root.translationKeys = gcr.coherentParagraphs.map(p => p.text);
            // print("TRANSLATION KEYS:", JSON.stringify(root.translationKeys));
            cloudTrans.translateStrings(root.translationKeys);
        }
    }

    GCloudTranslate {
        id: cloudTrans
        onError: (msg) => {
            root.handleError(msg);
        }
        onFinished: {
            var values = outputData.translations.map(translation => translation.translatedText);
            const keys = root.translationKeys;
            root.translation = ({});
            for (var i = 0; i < keys.length; i++) {
                Object.assign(root.translation, {
                    [keys[i]]: values[i]
                });
            }
            // print("TRANSLATION:", JSON.stringify(root.translation));
            root.loading = false;
            root.sampleColours();
        }
    }

    property real windowWidth: QsWindow.window.screen.width
    property real windowHeight: QsWindow.window.screen.height

    E4W.StyledImage {
        id: screenshotImage
        z: 1
        asynchronous: false
        width: root.windowWidth
        height: root.windowHeight
        source: Qt.resolvedUrl(root.screenshotPath)
        visible: false
    }

    Item {
        id: blurMaskItem
        z: 2
        width: root.windowWidth
        height: root.windowHeight
        layer.enabled: true
        visible: false
        Repeater {
            model: root.loading ? [] : root.visionParagraphs
            delegate: VisionBoundingBoxRect {
                readonly property string text: modelData.text
                readonly property string translatedText: root.translate(text)
                visible: translatedText != text
                scaleFactor: 1
            }
        }
    }

    E4W.MaskMultiEffect {
        z: 4
        implicitWidth: parent.width
        implicitHeight: parent.height
        width: parent.width
        height: parent.height

        // Mask
        source: screenshotImage
        maskSource: blurMaskItem

        // Blur
        blurEnabled: true
        blur: 1
        blurMax: 50
        blurMultiplier: root.scaleFactor
        autoPaddingEnabled: false
    }

    Item {
        id: textItems
        z: 999
        Repeater {
            model: root.loading ? [] : root.visionParagraphs
            // An entry looks like this:
            delegate: TextItem {}
        }
    }

    component VisionBoundingBoxRect: Rectangle {
        required property var modelData
        property real scaleFactor: root.scaleFactor
        property list<var> boundingVertices: modelData.boundingBox.vertices
        // caelestia4: Google Vision leaves out coordinates that are 0; read them as 0 instead of undefined/NaN
        function vx(i) { return boundingVertices[i]?.x ?? 0; }
        function vy(i) { return boundingVertices[i]?.y ?? 0; }
        property real unscaledX: vx(0)
        property real unscaledY: vy(0)
        property real unscaledWidth: vx(1) - vx(0)
        property real unscaledHeight: vy(3) - vy(0)
        
        // Calculate rotation based on first two vertices (top-left to top-right)
        property real dx: vx(1) - vx(0)
        property real dy: vy(1) - vy(0)
        transformOrigin: Item.TopLeft
        rotation: {
            // Note rotation in qml is degrees clockwise
            var angle = Math.atan2(dy, dx) * 180 / Math.PI;
            return angle;
        }
        
        x: unscaledX * scaleFactor
        y: unscaledY * scaleFactor
        width: unscaledWidth * scaleFactor
        height: unscaledHeight * scaleFactor
        radius: Tokens.rounding.extraSmall
    }

    component TextItem: VisionBoundingBoxRect {
        id: ti
        // {"boundingPoly": {"vertices": [{"x": 536,"y": 236},{"x": 583,"y": 236},{"x": 583,"y": 262},{"x": 536,"y": 262}]},"description": "宮坂"}
        readonly property string text: modelData.text
        readonly property string translatedText: root.translate(text)
        visible: translatedText != text
        required property int index

        // caelestia4: ColourSampler's answer for this paragraph; null (palette colours stay) until it comes, when it
        // is valid:false, or without the native module
        readonly property var sampleRect: root.paragraphRect(modelData)
        readonly property var colourResult: root.nativeColours ? (root.paragraphColours[index] ?? null) : null
        onColourResultChanged: ti.applyColourResult()
        Component.onCompleted: ti.applyColourResult()

        function applyColourResult() {
            if (!ti.colourResult?.valid)
                return;
            ti.applyColours(ti.colourResult.background, ti.colourResult.text);
        }

        function applyColours(background, text) {
            ti.color = E4F.ColorUtils.transparentize(background, 0.4);
            tiText.color = text;
        }

        color: Qt.alpha(Colours.palette.m3secondaryContainer, 0.6)
        Behavior on color {
            ColorAnimation {
                duration: 200
            }
        }

        // caelestia4: fallback when Caelestia4.Native is missing: end-4's per-paragraph magick | text_color.py
        Loader {
            // (the box is paragraphRect's, like the native path, so a missing 0 or rotated text no longer breaks magick)
            active: ti.visible && !root.nativeColours && ti.sampleRect.width > 0 && ti.sampleRect.height > 0
            sourceComponent: E4U.MultiTurnProcess {
                Component.onCompleted: {
                    runSequence([ //
                        [ //
                            "bash", "-c", //
                            // caelestia4: the escaped path is wrapped in single quotes, as the escape expects
                            `magick '${E4F.StringUtils.shellSingleQuoteEscape(root.screenshotPath)}' +repage -crop ${E4F.StringUtils.shellSingleQuoteEscape(ti.sampleRect.width)}x${E4F.StringUtils.shellSingleQuoteEscape(ti.sampleRect.height)}+${E4F.StringUtils.shellSingleQuoteEscape(ti.sampleRect.x)}+${E4F.StringUtils.shellSingleQuoteEscape(ti.sampleRect.y)} png:- | ${root.textColorDetectionScriptPath}`
                        ],
                        (out => {
                            // caelestia4: magick or the script failing leaves no output; keep the palette colours
                            if (!out || out.trim().length === 0)
                                return;
                            var colorData;
                            try {
                                colorData = JSON.parse(out);
                            } catch (e) {
                                return;
                            }
                            if (!colorData?.background || !colorData?.text)
                                return;
                            ti.applyColours(colorData.background, colorData.text);
                        })
                    ]);
                }
            }
        }

        E4W.SqueezedAnnotationStyledText {
            id: tiText
            width: parent.width
            height: parent.height
            text: ti.translatedText
            scaleFactor: root.scaleFactor

            Behavior on color {
                ColorAnimation {
                    duration: 200
                }
            }
        }
    }
}
