/*
    SmileOS V1 — Login Splash Hold & Fade Effect (KWin 6)
    Holds the final KSplash frame ("NOW SMILE.") seamlessly using a single
    continuous animation curve with top-level duration (no delay gap).

    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

var loginEffect = {
    isFadeToBlack: false,
    holdMs: 1800,
    loadConfig: function () {
        loginEffect.isFadeToBlack = effect.readConfig("FadeToBlack", false);
        var rawHold = Number(effect.readConfig("HoldDurationMs", 1800));
        if (isNaN(rawHold)) {
            rawHold = 1800;
        }
        loginEffect.holdMs = Math.max(0, Math.min(5000, Math.round(rawHold)));
    },
    isLoginSplash: function (window) {
        return window.windowClass === "ksplashqml ksplashqml";
    },
    fadeOut: function (window) {
        // Single continuous InExpo curve: holds at ~91-100% for most of the
        // duration (~1.65 s at 2400 ms), then smoothly dissolves with zero gap.
        animate({
            window: window,
            duration: animationTime(loginEffect.holdMs + 600),
            curve: QEasingCurve.InExpo,
            type: Effect.Opacity,
            from: 1.0,
            to: 0.0
        });
    },
    fadeToBlack: function (window) {
        var halfDur = Math.round(animationTime(loginEffect.holdMs + 600) / 2);
        animate({
            window: window,
            duration: halfDur,
            animations: [{
                type: Effect.Brightness,
                from: 1.0,
                to: 0.0
            }, {
                type: Effect.Opacity,
                from: 1.0,
                to: 0.0,
                delay: halfDur
            }, {
                type: Effect.Brightness,
                from: 0.0,
                to: 0.0,
                delay: halfDur
            }]
        });
    },
    closed: function (window) {
        if (!loginEffect.isLoginSplash(window)) {
            return;
        }
        if (window.smileLoginAnimated) {
            return;
        }
        window.smileLoginAnimated = true;
        if (loginEffect.isFadeToBlack === true) {
            loginEffect.fadeToBlack(window);
        } else {
            loginEffect.fadeOut(window);
        }
    },
    init: function () {
        effect.configChanged.connect(loginEffect.loadConfig);
        effects.windowClosed.connect(loginEffect.closed);
        loginEffect.loadConfig();
    }
};
loginEffect.init();
