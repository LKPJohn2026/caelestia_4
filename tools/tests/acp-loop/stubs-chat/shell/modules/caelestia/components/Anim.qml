import QtQuick

NumberAnimation {
    enum Type { StandardSmall = 0, Standard, StandardLarge, StandardExtraLarge, EmphasizedSmall, Emphasized,
        EmphasizedLarge, EmphasizedExtraLarge, FastSpatial, DefaultSpatial, SlowSpatial, FastEffects, DefaultEffects,
        SlowEffects }
    property int type: Anim.DefaultSpatial
    duration: 1
}
