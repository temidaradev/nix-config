#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/config/values/types/FloatValue.hpp>
#include <hyprland/src/config/values/types/IntValue.hpp>
#include <hyprland/src/config/values/types/StringValue.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/devices/IPointer.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>

#include <wayland-server-core.h>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

extern "C" {
#include <lauxlib.h>
#include <lua.h>
}

namespace {

HANDLE PHANDLE = nullptr;

int getCfgInt(const std::string& name, int fallback) {
    const auto opt = CConfigValue<Config::INTEGER>("plugin:kinetic-scroll:" + name);
    return opt.good() ? static_cast<int>(*opt) : fallback;
}

double getCfgFloat(const std::string& name, double fallback) {
    const auto opt = CConfigValue<Config::FLOAT>("plugin:kinetic-scroll:" + name);
    return opt.good() ? static_cast<double>(*opt) : fallback;
}

std::string getCfgString(const std::string& name, const std::string& fallback) {
    const auto opt = CConfigValue<Config::STRING>("plugin:kinetic-scroll:" + name);
    return opt.good() ? *opt : fallback;
}

std::string toLower(std::string s) {
    for (auto& c : s)
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

bool classLooksLikeBrowser(const std::string& rawClass) {
    const auto cls = toLower(rawClass);
    return cls.find("helium") != std::string::npos ||
           cls.find("firefox") != std::string::npos ||
           cls.find("chrom") != std::string::npos ||
           cls.find("brave") != std::string::npos ||
           cls.find("vivaldi") != std::string::npos ||
           cls.find("opera") != std::string::npos ||
           cls.find("librewolf") != std::string::npos ||
           cls.find("floorp") != std::string::npos ||
           cls.find("waterfox") != std::string::npos ||
           cls.find("zen") != std::string::npos ||
           cls.find("epiphany") != std::string::npos;
}

bool classInList(const std::string& rawClass, std::string list) {
    const auto cls = toLower(rawClass);
    for (auto& c : list)
        c = (c == ',') ? ' ' : static_cast<char>(std::tolower(static_cast<unsigned char>(c)));

    std::istringstream iss(list);
    for (std::string item; iss >> item;) {
        if (item == cls)
            return true;
    }
    return false;
}

class CKineticScroll {
  public:
    CKineticScroll() {
        auto* loop   = g_pCompositor->m_wlEventLoop;
        m_decayTimer = wl_event_loop_add_timer(loop, onDecayTimer, this);
        m_idleTimer  = wl_event_loop_add_timer(loop, onIdleTimer, this);
    }

    ~CKineticScroll() {
        if (m_decayTimer)
            wl_event_source_remove(m_decayTimer);
        if (m_idleTimer)
            wl_event_source_remove(m_idleTimer);
    }

    void setAppRule(const std::string& appClass, bool enabled) {
        m_perAppRules[toLower(appClass)] = enabled;
    }

    void setDefaultAppRule(bool enabled) {
        m_defaultEnabled = enabled;
    }

    void resetAppRules() {
        m_perAppRules.clear();
        m_defaultEnabled = true;
    }

    void attachTouchpads() {
        if (!g_pInputManager)
            return;

        for (const auto& pointer : g_pInputManager->m_pointers) {
            if (!pointer || !pointer->m_isTouchpad)
                continue;

            const auto key = reinterpret_cast<uintptr_t>(pointer.get());
            if (m_hookedPointers.contains(key))
                continue;

            m_hookedPointers.insert(key);

            m_touchpadListeners.emplace_back(pointer->m_pointerEvents.frame.listen([this] {
                onTouchpadFrame();
            }));
            m_touchpadListeners.emplace_back(pointer->m_pointerEvents.motion.listen([this](const IPointer::SMotionEvent&) {
                onTouchpadContact();
            }));
            m_touchpadListeners.emplace_back(pointer->m_pointerEvents.holdBegin.listen([this](const IPointer::SHoldBeginEvent&) {
                onTouchpadContact();
            }));
            m_touchpadListeners.emplace_back(pointer->m_events.destroy.listen([this, key] {
                m_hookedPointers.erase(key);
            }));
        }
    }

    void onAxis(const IPointer::SAxisEvent& e) {
        if (!getCfgInt("enabled", 1)) {
            stopKinetic();
            return;
        }

        // Only add inertia for touchpad finger scrolling (leave real mouse wheels untouched).
        if (e.source != WL_POINTER_AXIS_SOURCE_FINGER)
            return;

        attachTouchpads();

        auto surf = currentFocusSurface();
        if (!surf) {
            stopKinetic();
            return;
        }

        auto win = windowForSurface(surf);
        if (!shouldProcessTarget(win)) {
            stopKinetic();
            return;
        }

        const auto surfKey = reinterpret_cast<uintptr_t>(surf.get());
        if (m_targetSurfaceKey != 0 && surfKey != m_targetSurfaceKey)
            stopKinetic();

        if (e.delta == 0.0) {
            // Finger lifted (or one axis stopped).
            if (e.axis == WL_POINTER_AXIS_VERTICAL_SCROLL)
                m_stoppedVInFrame = true;
            else
                m_stoppedHInFrame = true;
            m_gotZeroStopInFrame = true;
            m_lastStopTimeMs     = e.timeMs;
            return;
        }

        // Real finger movement: cancel any running coast immediately.
        if (m_decaying)
            stopKinetic();

        const double factor      = effectiveTouchpadFactor(win);
        const double scaledDelta = e.delta * factor * getCfgFloat("velocity_scale", 1.0);

        m_tracking          = true;
        m_gotNonZeroInFrame = true;
        m_targetSurfaceKey  = surfKey;
        m_targetIsWindow    = (win != nullptr);

        // Compute instantaneous velocity in axis-units per ms.
        constexpr double alpha = 0.45;
        if (e.axis == WL_POINTER_AXIS_VERTICAL_SCROLL) {
            const uint32_t dtRaw = (m_lastTimeVMs > 0 && e.timeMs > m_lastTimeVMs) ? (e.timeMs - m_lastTimeVMs) : 0;
            const double   dt    = (dtRaw > 0 && dtRaw < 80) ? std::clamp<double>(dtRaw, 3.0, 60.0) : 10.0;
            const double   inst  = scaledDelta / dt;
            if (m_lastTimeVMs > 0 && dtRaw > 0 && dtRaw < 120 && (inst * m_velV >= 0.0))
                m_velV = alpha * inst + (1.0 - alpha) * m_velV;
            else
                m_velV = inst;
            m_lastTimeVMs = e.timeMs;
        } else {
            const uint32_t dtRaw = (m_lastTimeHMs > 0 && e.timeMs > m_lastTimeHMs) ? (e.timeMs - m_lastTimeHMs) : 0;
            const double   dt    = (dtRaw > 0 && dtRaw < 80) ? std::clamp<double>(dtRaw, 3.0, 60.0) : 10.0;
            const double   inst  = scaledDelta / dt;
            if (m_lastTimeHMs > 0 && dtRaw > 0 && dtRaw < 120 && (inst * m_velH >= 0.0))
                m_velH = alpha * inst + (1.0 - alpha) * m_velH;
            else
                m_velH = inst;
            m_lastTimeHMs = e.timeMs;
        }

        m_lastNonZeroMs = e.timeMs;

        // If fingers stop moving while remaining on the pad, expire stale velocity.
        wl_event_source_timer_update(m_idleTimer, getCfgInt("idle_timeout_ms", 85));
        wl_event_source_timer_update(m_decayTimer, 0);
    }

    void onTouchpadFrame() {
        const bool hadNonZero = m_gotNonZeroInFrame;
        const bool hadStop    = m_gotZeroStopInFrame;
        const bool stoppedV   = m_stoppedVInFrame;
        const bool stoppedH   = m_stoppedHInFrame;

        m_gotNonZeroInFrame  = false;
        m_gotZeroStopInFrame = false;
        m_stoppedVInFrame    = false;
        m_stoppedHInFrame    = false;

        if (!m_tracking)
            return;

        if (hadNonZero) {
            // If one axis stopped while the other kept moving, kill the stopped axis's velocity
            // so a vertical scroll doesn't drift horizontally on release.
            if (stoppedV)
                m_velV = 0.0;
            if (stoppedH)
                m_velH = 0.0;
            return;
        }

        if (hadStop) {
            const uint32_t pauseMs = (m_lastStopTimeMs >= m_lastNonZeroMs) ? (m_lastStopTimeMs - m_lastNonZeroMs) : 0;
            if (pauseMs > static_cast<uint32_t>(getCfgInt("max_lift_gap_ms", 75))) {
                stopKinetic();
                return;
            }
            beginDecay();
        }
    }

    void onTouchpadContact() {
        if (m_tracking || m_decaying)
            stopKinetic();
    }

    void onButtonPressed() {
        if (m_tracking || m_decaying)
            stopKinetic();
    }

    void onActiveWindowChanged() {
        // Only cancel if we were coasting a normal window (not a Quickshell layer surface).
        if (m_decaying && m_targetIsWindow)
            stopKinetic();
    }

    void stopKinetic() {
        m_velV               = 0.0;
        m_velH               = 0.0;
        m_tracking           = false;
        m_decaying           = false;
        m_gotNonZeroInFrame  = false;
        m_gotZeroStopInFrame = false;
        m_stoppedVInFrame    = false;
        m_stoppedHInFrame    = false;
        m_lastTimeVMs        = 0;
        m_lastTimeHMs        = 0;
        m_lastNonZeroMs      = 0;
        m_lastStopTimeMs     = 0;
        m_targetSurfaceKey   = 0;
        m_targetIsWindow     = false;

        if (m_idleTimer)
            wl_event_source_timer_update(m_idleTimer, 0);
        if (m_decayTimer)
            wl_event_source_timer_update(m_decayTimer, 0);
    }

  private:
    static SP<CWLSurfaceResource> currentFocusSurface() {
        if (!g_pSeatManager)
            return nullptr;
        return g_pSeatManager->m_state.pointerFocus.lock();
    }

    static PHLWINDOW windowForSurface(const SP<CWLSurfaceResource>& surf) {
        if (!surf)
            return nullptr;
        return Desktop::viewState()->query().type(Desktop::View::VIEW_TYPE_WINDOW).surface(surf).runWindow();
    }

    bool shouldProcessTarget(const PHLWINDOW& win) const {
        // Layer-shell surfaces (Quickshell sidebar, popups, app drawer, dock, etc.) have win == nullptr.
        if (!win)
            return m_defaultEnabled;

        const auto& appId = win->metadata().appID();
        const auto  key   = toLower(appId);

        if (classInList(appId, getCfgString("disabled_classes", "")))
            return false;

        if (const auto it = m_perAppRules.find(key); it != m_perAppRules.end())
            return it->second;

        if (getCfgInt("disable_in_browser", 1) && classLooksLikeBrowser(appId))
            return false;

        return m_defaultEnabled;
    }

    static double effectiveTouchpadFactor(const PHLWINDOW& win) {
        static auto PTOUCHPADSCROLLFACTOR = CConfigValue<Config::FLOAT>("input:touchpad:scroll_factor");
        double      factor                = PTOUCHPADSCROLLFACTOR.good() ? static_cast<double>(*PTOUCHPADSCROLLFACTOR) : 1.0;

        if (g_pInputManager) {
            for (const auto& p : g_pInputManager->m_pointers) {
                if (p && p->m_isTouchpad && p->m_scrollFactor.has_value()) {
                    factor = static_cast<double>(*p->m_scrollFactor);
                    break;
                }
            }
        }

        if (win && win->isScrollTouchpadOverridden())
            factor = static_cast<double>(win->getScrollTouchpad());

        return factor;
    }

    void beginDecay() {
        if (!m_tracking)
            return;

        const double minVel = getCfgFloat("min_velocity", 0.03);
        const double maxVel = getCfgFloat("max_velocity", 14.0);

        // Zero out stale axis velocity if only one axis moved recently.
        if (m_lastStopTimeMs > m_lastTimeVMs && (m_lastStopTimeMs - m_lastTimeVMs) > 65)
            m_velV = 0.0;
        if (m_lastStopTimeMs > m_lastTimeHMs && (m_lastStopTimeMs - m_lastTimeHMs) > 65)
            m_velH = 0.0;

        m_velV = std::clamp(m_velV, -maxVel, maxVel);
        m_velH = std::clamp(m_velH, -maxVel, maxVel);

        if (std::hypot(m_velV, m_velH) < minVel) {
            stopKinetic();
            return;
        }

        m_tracking      = false;
        m_decaying      = true;
        m_lastDecayTick = std::chrono::steady_clock::now();

        wl_event_source_timer_update(m_idleTimer, 0);
        wl_event_source_timer_update(m_decayTimer, std::max(4, getCfgInt("interval_ms", 8)));
    }

    static int onIdleTimer(void* data) {
        auto* self = static_cast<CKineticScroll*>(data);
        if (self->m_tracking) {
            // Fingers paused on the touchpad: discard stale velocity so a later lift doesn't fling.
            self->m_velV = 0.0;
            self->m_velH = 0.0;
        }
        return 0;
    }

    static int onDecayTimer(void* data) {
        auto* self = static_cast<CKineticScroll*>(data);
        if (!self->m_decaying)
            return 0;

        auto surf = currentFocusSurface();
        if (!surf) {
            self->stopKinetic();
            return 0;
        }

        const auto surfKey = reinterpret_cast<uintptr_t>(surf.get());
        if (getCfgInt("stop_on_target_change", 1) && self->m_targetSurfaceKey != 0 && surfKey != self->m_targetSurfaceKey) {
            self->stopKinetic();
            return 0;
        }

        auto win = windowForSurface(surf);
        if (!self->shouldProcessTarget(win)) {
            self->stopKinetic();
            return 0;
        }

        const auto   now  = std::chrono::steady_clock::now();
        const double dtMs = std::clamp(
            std::chrono::duration<double, std::milli>(now - self->m_lastDecayTick).count(),
            1.0,
            40.0);
        self->m_lastDecayTick = now;

        const double decelPer16Ms = std::clamp(getCfgFloat("decel", 0.945), 0.5, 0.995);
        const double decay        = std::pow(decelPer16Ms, dtMs / 16.0);
        self->m_velV *= decay;
        self->m_velH *= decay;

        const double minVel = getCfgFloat("min_velocity", 0.03);
        const bool   hasV   = std::abs(self->m_velV) >= minVel;
        const bool   hasH   = std::abs(self->m_velH) >= minVel;

        if (!hasV && !hasH) {
            self->stopKinetic();
            return 0;
        }

        const uint32_t timeMs = static_cast<uint32_t>(
            std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count());

        bool sent = false;
        if (hasV) {
            const double stepV = self->m_velV * dtMs;
            if (std::abs(stepV) >= 0.02) {
                g_pSeatManager->sendPointerAxis(
                    timeMs,
                    WL_POINTER_AXIS_VERTICAL_SCROLL,
                    stepV,
                    0,
                    0,
                    WL_POINTER_AXIS_SOURCE_CONTINUOUS,
                    WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL);
                sent = true;
            }
        }
        if (hasH) {
            const double stepH = self->m_velH * dtMs;
            if (std::abs(stepH) >= 0.02) {
                g_pSeatManager->sendPointerAxis(
                    timeMs,
                    WL_POINTER_AXIS_HORIZONTAL_SCROLL,
                    stepH,
                    0,
                    0,
                    WL_POINTER_AXIS_SOURCE_CONTINUOUS,
                    WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL);
                sent = true;
            }
        }
        if (sent)
            g_pSeatManager->sendPointerFrame();

        wl_event_source_timer_update(self->m_decayTimer, std::max(4, getCfgInt("interval_ms", 8)));
        return 0;
    }

    wl_event_source* m_decayTimer = nullptr;
    wl_event_source* m_idleTimer  = nullptr;

    double                                m_velV               = 0.0;
    double                                m_velH               = 0.0;
    bool                                  m_tracking           = false;
    bool                                  m_decaying           = false;
    bool                                  m_gotNonZeroInFrame  = false;
    bool                                  m_gotZeroStopInFrame = false;
    bool                                  m_stoppedVInFrame    = false;
    bool                                  m_stoppedHInFrame    = false;
    uint32_t                              m_lastTimeVMs        = 0;
    uint32_t                              m_lastTimeHMs        = 0;
    uint32_t                              m_lastNonZeroMs      = 0;
    uint32_t                              m_lastStopTimeMs     = 0;
    uintptr_t                             m_targetSurfaceKey   = 0;
    bool                                  m_targetIsWindow     = false;
    std::chrono::steady_clock::time_point m_lastDecayTick{};

    bool                                               m_defaultEnabled = true;
    std::unordered_map<std::string, bool>              m_perAppRules;
    std::unordered_set<uintptr_t>                      m_hookedPointers;
    std::vector<Hyprutils::Signal::CHyprSignalListener> m_touchpadListeners;
};

CKineticScroll* g_kinetic = nullptr;

Hyprutils::Signal::CHyprSignalListener g_axisListener;
Hyprutils::Signal::CHyprSignalListener g_buttonListener;
Hyprutils::Signal::CHyprSignalListener g_swipeListener;
Hyprutils::Signal::CHyprSignalListener g_pinchListener;
Hyprutils::Signal::CHyprSignalListener g_windowListener;
Hyprutils::Signal::CHyprSignalListener g_preReloadListener;

int luaEnable(lua_State* L) {
    const char* cls = luaL_checkstring(L, 1);
    if (g_kinetic)
        g_kinetic->setAppRule(cls, true);
    return 0;
}

int luaDisable(lua_State* L) {
    const char* cls = luaL_checkstring(L, 1);
    if (g_kinetic)
        g_kinetic->setAppRule(cls, false);
    return 0;
}

int luaEnableDefault(lua_State*) {
    if (g_kinetic)
        g_kinetic->setDefaultAppRule(true);
    return 0;
}

int luaDisableDefault(lua_State*) {
    if (g_kinetic)
        g_kinetic->setDefaultAppRule(false);
    return 0;
}

int luaResetRules(lua_State*) {
    if (g_kinetic)
        g_kinetic->resetAppRules();
    return 0;
}

} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    using namespace Config::Values;
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CIntValue>("plugin:kinetic-scroll:enabled", "Enable kinetic touchpad scrolling", 1));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CFloatValue>("plugin:kinetic-scroll:decel", "Decay multiplier per 16ms", 0.945F));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CFloatValue>("plugin:kinetic-scroll:min_velocity", "Minimum velocity (axis-units/ms) before stopping", 0.03F));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CFloatValue>("plugin:kinetic-scroll:max_velocity", "Maximum initial velocity (axis-units/ms)", 14.0F));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CFloatValue>("plugin:kinetic-scroll:velocity_scale", "Multiplier applied to initial fling velocity", 1.0F));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CIntValue>("plugin:kinetic-scroll:interval_ms", "Decay tick interval in ms", 8));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CIntValue>("plugin:kinetic-scroll:idle_timeout_ms", "Pause duration (ms) before velocity expires", 85));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CIntValue>("plugin:kinetic-scroll:max_lift_gap_ms", "Max gap (ms) between last motion and lift to start coasting", 75));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CIntValue>("plugin:kinetic-scroll:disable_in_browser", "Disable kinetic scrolling in browsers", 1));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CIntValue>("plugin:kinetic-scroll:stop_on_target_change", "Stop inertia when pointer leaves scrolled surface", 1));
    HyprlandAPI::addConfigValueV2(PHANDLE, makeShared<CStringValue>("plugin:kinetic-scroll:disabled_classes", "Comma/space separated classes to exclude", ""));

    g_kinetic = new CKineticScroll();
    g_kinetic->attachTouchpads();

    HyprlandAPI::addLuaFunction(PHANDLE, "kinetic_scroll", "enable", luaEnable);
    HyprlandAPI::addLuaFunction(PHANDLE, "kinetic_scroll", "disable", luaDisable);
    HyprlandAPI::addLuaFunction(PHANDLE, "kinetic_scroll", "enable_default", luaEnableDefault);
    HyprlandAPI::addLuaFunction(PHANDLE, "kinetic_scroll", "disable_default", luaDisableDefault);
    HyprlandAPI::addLuaFunction(PHANDLE, "kinetic_scroll", "reset_rules", luaResetRules);

    g_axisListener = Event::bus()->m_events.input.mouse.axis.listen([](const IPointer::SAxisEvent& e, Event::SCallbackInfo&) {
        if (g_kinetic)
            g_kinetic->onAxis(e);
    });
    g_buttonListener = Event::bus()->m_events.input.mouse.button.listen([](const IPointer::SButtonEvent& e, Event::SCallbackInfo&) {
        if (g_kinetic && e.state == WL_POINTER_BUTTON_STATE_PRESSED)
            g_kinetic->onButtonPressed();
    });
    g_swipeListener = Event::bus()->m_events.gesture.swipe.begin.listen([](const IPointer::SSwipeBeginEvent&, Event::SCallbackInfo&) {
        if (g_kinetic)
            g_kinetic->onTouchpadContact();
    });
    g_pinchListener = Event::bus()->m_events.gesture.pinch.begin.listen([](const IPointer::SPinchBeginEvent&, Event::SCallbackInfo&) {
        if (g_kinetic)
            g_kinetic->onTouchpadContact();
    });
    g_windowListener = Event::bus()->m_events.window.active.listen([](PHLWINDOW, Desktop::eFocusReason) {
        if (g_kinetic)
            g_kinetic->onActiveWindowChanged();
    });
    g_preReloadListener = Event::bus()->m_events.config.preReload.listen([] {
        if (g_kinetic)
            g_kinetic->resetAppRules();
    });

    return {"hypr-kinetic-scroll", "120Hz compositor-level kinetic touchpad scrolling (windows + layer-shell)", "temidaradev", "0.2"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    g_axisListener.reset();
    g_buttonListener.reset();
    g_swipeListener.reset();
    g_pinchListener.reset();
    g_windowListener.reset();
    g_preReloadListener.reset();

    delete g_kinetic;
    g_kinetic = nullptr;
}
