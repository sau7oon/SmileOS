/*
    SPDX-License-Identifier: GPL-2.0-or-later
    SmileOS V1 — Wallpaper Configuration UI
*/

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: root

    property alias cfg_ShowHud: showHudCheck.checked
    property alias cfg_ShowGrid: showGridCheck.checked
    property alias cfg_ShowCrimsonStripe: showCrimsonStripeCheck.checked
    property alias cfg_ShowScanline: showScanlineCheck.checked
    property alias cfg_DisableBlur: disableBlurCheck.checked

    QQC2.CheckBox {
        id: showHudCheck
        Kirigami.FormData.label: "HUD Overlay:"
        text: "Show SmileOS Machine Access HUD and frame"
    }

    QQC2.CheckBox {
        id: showGridCheck
        Kirigami.FormData.label: "Blueprint Grid:"
        text: "Show technical engineering grid"
    }

    QQC2.CheckBox {
        id: showCrimsonStripeCheck
        Kirigami.FormData.label: "Crimson Stripe:"
        text: "Show vertical #E60019 stripe behind V1 diagram"
    }

    QQC2.CheckBox {
        id: showScanlineCheck
        Kirigami.FormData.label: "Scanline:"
        text: "Animate subtle scanline sweep over V1 diagram"
    }

    QQC2.CheckBox {
        id: disableBlurCheck
        Kirigami.FormData.label: "Sharp Background:"
        text: "Disable KDE background blur while entering password"
    }
}
