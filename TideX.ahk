#Requires AutoHotkey v2.0
#SingleInstance Force
DllCall("SetThreadDpiAwarenessContext", "ptr", -4)
CoordMode "Pixel", "Screen"
CoordMode "Mouse", "Screen"
SendMode "Event"
SetMouseDelay -1
SetKeyDelay -1, 35
ProcessSetPriority "High"
ListLines 0
KeyHistory 0
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetTitleMatchMode 3

; settings and logs live in a hidden AppData folder, not next to the script
DATA := A_AppData "\TideX"
DirCreate(DATA)
for pattern in ["tidex.ini", "tidex_*.txt", "tidex_*.png", "tidex_*.bmp"]    ; move old ones there
    try FileMove(A_ScriptDir "\" pattern, DATA, 1)
INI := DATA "\tidex.ini", IMG := DATA "\tidex_shake.bmp"
c := {autoEquip:1, rodSlot:1, autoCast:1, autoShake:1, autoReel:1, autoSell:0, lowGfx:1, gfxSet:0, useEnter:1, castDelay:0.5, castHold:0.6
    , timeout:40, shakeVar:60, tol:14, predict:0.12, dead:8, sellEvery:10, sellX:0, sellY:0
    , muts:"", maxRolls:10, fish:"0x434B5B", bar:"0xFFFFFF|0xF1F1F1", size:0.5, onTop:0, untilMut:0}
for k, v in c.OwnProps() {
    val := IniRead(INI, "tidex", k, v)
    c.%k% := (IsNumber(val) && k != "fish" && k != "bar") ? val + 0 : val
}
st := {on:false, busy:false, state:"Idle", msg:"Ready to start!", reels:0, casts:0, shakes:0, secs:0, held:false, nav:false, whiteRod:false, appraising:false, rolls:0, sold:0, totalRolls:0, hits:0, last:"-"}
MUTS := ["Albino","Darkened","Negative","Glossy","Bioluminescent","Lunar","Translucent","Electric","Hexed","Silver","Entrenched","Frozen"
    ,"Mosaic","Scorched","Amber","Abyssal","Coral","Decayed","Gusty","Poisoned","Fossilized","Vined","Crimson","Honey"
    ,"Midas","Petrified","Boreal","Fallen","Greedy","Spirit","Mourned","Mythical","Shrouded","Shiny","Sparkling","Alpha"
    ,"Big","Giant","Rotten","Festive","Jolly","Summer","Beached","Lucky Gold"]
page := "Home", hits := [], shown := "", g := 0
SC := c.size * A_ScreenDPI / 96
rodAt := 0, tapNow := false, lulAt := 0, tappedAt := 0, lockFn := "", lockAt := 0, scanMs := 0
shapeAt := 0    ; last time the backup detector found the reel

DllCall("LoadLibrary", "str", "gdiplus")
si := Buffer(24, 0), NumPut("uint", 1, si)
DllCall("gdiplus\GdiplusStartup", "ptr*", &token := 0, "ptr", si, "ptr", 0)

win := Gui("-Caption -DPIScale", "TideX")
pic := win.AddPicture("x0 y0 +0x4000000 w" Round(1080*SC) " h" Round(638*SC))
win.SetFont("s" Round(Max(17 * SC, 11 * A_ScreenDPI / 96) * 72 / A_ScreenDPI), "Segoe UI")
search := win.AddEdit("Hidden -E0x200 Background231F38 cF1EEFC x" Round(520*SC) " y" Round(137*SC) " w" Round(300*SC) " h" Round(36*SC))
SendMessage(0x1501, 1, StrPtr("Search mutations..."), search)    ; grey hint text
search.OnEvent("Change", (*) => Draw())
OnMessage(0x201, Press)
OnMessage(0x203, Press)
if c.onTop
    win.Opt("+AlwaysOnTop")
HideFromMacro()
win.OnEvent("Close", (*) => ExitApp())
OnExit((*) => Hold(false))
; ----- updates -----
; raise VERSION every time you release, and put the same number in version.txt
VERSION := "1.0"
; paste the folder address of your GitHub raw files here, ending with /
UPDATE_URL := "https://raw.githubusercontent.com/crondawg2023-glitch/tidex/main/"
OnError(LogError)    ; writes any error to tidex_error.txt, then shows it as usual
LogError(err, mode) {
    try FileAppend(Type(err) ": " err.Message " | " err.What " | " err.Extra " (line " err.Line ")`n" err.Stack "`n", DATA "\tidex_error.txt")
    return 0
}
Draw()
SetTimer(CheckForUpdate, -1500)
win.Show("w" Round(1080*SC) " h" Round(638*SC))
SetIcon()
SetTimer(Draw, 200)
SetTimer(CenterMouse, 3000)

F1:: Start()
F3:: Stop()
F4:: StartAppraise()

Save() {
    for k, v in c.OwnProps()
        IniWrite(v, INI, "tidex", k)
}
Start() {
    MoveOutOfWay()
    st.appraising := false
    try FileDelete(DATA "\tidex_log.txt")
    if !st.on
        st.whiteRod := false    ; forget the rod type, in case you switched rods
    st.on := true, st.msg := "Click into Roblox"
    if !st.busy
        SetTimer(MacroLoop, -10)
}
Stop() {
    st.on := false, st.appraising := false, st.msg := "Stopped"
    Hold(false)
    Click "Up"    ; let go of the mouse no matter what
}
Hold(down) {
    if (down != st.held) {
        Click(down ? "Down" : "Up")
        st.held := down
    }
}

; ---------- screen reading ----------
Grab(x, y, w, h) {
    static cache := Map(), mdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    wasCritical := Critical("On")
    hdc := DllCall("GetDC", "ptr", 0, "ptr")
    if !cache.Has(w "x" h) {
        bi := Buffer(40, 0)
        NumPut("uint", 40, "int", w, "int", -h, "ushort", 1, "ushort", 32, bi)
        hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
        cache[w "x" h] := {hbm: hbm, Ptr: bits, Size: w * h * 4}
    }
    shot := cache[w "x" h]
    DllCall("SelectObject", "ptr", mdc, "ptr", shot.hbm)
    DllCall("BitBlt", "ptr", mdc, "int", 0, "int", 0, "int", w, "int", h, "ptr", hdc, "int", x, "int", y, "uint", 0xCC0020)
    DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
    Critical(wasCritical)
    return shot
}
Ms() {
    static freq := 0
    if !freq
        DllCall("QueryPerformanceFrequency", "int64*", &freq)
    DllCall("QueryPerformanceCounter", "int64*", &t := 0)
    return t * 1000 / freq
}
Near(a, b) => Abs((a >> 16 & 255) - (b >> 16 & 255)) <= c.tol && Abs((a >> 8 & 255) - (b >> 8 & 255)) <= c.tol && Abs((a & 255) - (b & 255)) <= c.tol

; one screenshot per check, searched in memory (middle 60% of the screen)
; ---------- Halibut Harpoon: purple bar, black fish marker (the blue streaks are only an effect) ----------
FindPurple(&fx, &bx, &row) {
    global rodAt
    static seen := 0, lastFish := 0, lastBar := 0, lastRow := 0
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    left := Round(ww * 0.302), w := Round(ww * 0.394)
    top := Round(wh * 0.851), h := Round(wh * 0.875) - top
    buf := Grab(wx + left, wy + top, w, h)
    At(x, r) => NumGet(buf, ((Round(wh * r) - top) * w + x) * 4, "uint") & 0xFFFFFF
    High(p) => Max(p >> 16 & 255, p >> 8 & 255, p & 255)
    marks := [], bars := [], purple := 0
    Loop w {
        x := A_Index - 1
        dark := 0
        for r in [0.8525, 0.856, 0.866, 0.873]
            dark += High(At(x, r)) < 60
        if (dark >= 3)
            Extend(marks, x, 1)
        violet := false, lit := false
        for r in [0.8555, 0.865] {
            p := At(x, r), red := p >> 16 & 255, gr := p >> 8 & 255, b := p & 255
            if (b > 80 && b - red > 40 && b - gr > 40) {
                violet := true
                if (red >= 58 && b >= 130 && b <= 200)    ; the bar is lighter than its track
                    lit := true
            }
        }
        purple += violet
        if lit
            Extend(bars, x, Round(30 * k))
    }
    len := 0
    for seg in bars
        if (seg[2] - seg[1] > len)
            len := seg[2] - seg[1], mid := (seg[1] + seg[2]) / 2
    ; if two dark things show up, take the one nearest to where the fish just was
    mark := -1, near := 100000
    for m in marks
        if (m[2] - m[1] + 1 >= 2 * k && m[2] - m[1] + 1 <= 10 * k) {
            pos := wx + left + (m[1] + m[2]) / 2
            off := Ms() - seen < 1000 ? Abs(pos - lastFish) : 0
            if (off < near)
                near := off, mark := pos
        }
    good := purple > w * 0.6 && len > w * 0.05 && len < w * 0.9
    if (good && mark >= 0) {
        seen := Ms(), lastFish := mark
        lastBar := wx + left + mid, lastRow := Round(wy + wh * 0.861)
    } else if (Ms() - seen > 800)
        return false
    else if good
        lastBar := wx + left + mid    ; marker hidden by an effect: keep following the bar
    fx := lastFish, bx := lastBar, row := lastRow, rodAt := Ms()
    return true
}
; ---------- Candy Cane Clobber: white bar, dark track, slate blue fish marker ----------
FindWhite(&fx, &bx, &row) {
    global rodAt
    static seen := 0, lastFx := 0, lastBx := 0, lastRow := 0, full := 0
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    left := Round(ww * 0.298), w := Round(ww * 0.404)
    top := Round(wh * 0.845), h := Round(wh * 0.88) - top
    buf := Grab(wx + left, wy + top, w, h)
    At(x, r) => NumGet(buf, ((Round(wh * r) - top) * w + x) * 4, "uint") & 0xFFFFFF
    Low(p) => Min(p >> 16 & 255, p >> 8 & 255, p & 255)
    High(p) => Max(p >> 16 & 255, p >> 8 & 255, p & 255)
    Slate(p) => Abs((p >> 16 & 255) - 69) <= 16 && Abs((p >> 8 & 255) - 72) <= 16 && Abs((p & 255) - 90) <= 16
    if (Ms() - seen > 1000)
        full := 0
    ; the marker is checked at three heights, so a slash across one doesn't hide it
    marks := [], bars := [], plain := 0
    Loop w {
        x := A_Index - 1
        if (Slate(At(x, 0.848)) + Slate(At(x, 0.861)) + Slate(At(x, 0.876)) >= 2)
            Extend(marks, x, 1)
        for r in [0.855, 0.868]
            if (Low(At(x, r)) > 190) {
                Extend(bars, x, Round(32 * k))
                break
            }
        p := At(x, 0.861)
        plain += High(p) <= 100 || Low(p) > 190
    }
    mark := -1, len := 0
    for m in marks
        if (m[2] - m[1] >= 2 * k && m[2] - m[1] <= 12 * k)
            mark := (m[1] + m[2]) / 2
    for seg in bars
        if (seg[2] - seg[1] > len)
            len := seg[2] - seg[1], mid := (seg[1] + seg[2]) / 2
    good := plain > w * 0.8 && len > w * 0.05 && len < w * 0.9
    if (good && mark >= 0) {
        lastFx := wx + left + mark, lastRow := Round(wy + wh * 0.861)
        ; a bar that suddenly looks much shorter is just covered by an effect
        if (len >= full * 0.85)
            lastBx := wx + left + mid, full := Max(full, len)
        seen := Ms()
    } else if (Ms() - seen > 600)
        return false
    else if (good && len >= full * 0.85)
        lastBx := wx + left + mid    ; marker hidden: keep following the bar
    fx := lastFx, bx := lastBx, row := lastRow, rodAt := Ms()
    return true
}
; ---------- Noiseform: glowing green bar, black fish line. The 3 zones are ignored ----------
FindNoise(&fx, &bx, &row) {
    global rodAt
    static seen := 0, lastFx := 0, lastBx := 0, lastRow := 0, full := 0, cand := 0, candAt := 0
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    left := Round(ww * 0.298), w := Round(ww * 0.404)
    top := Round(wh * 0.840), h := Round(wh * 0.882) - top
    buf := Grab(wx + left, wy + top, w, h)
    At(x, r) => NumGet(buf, ((Round(wh * r) - top) * w + x) * 4, "uint") & 0xFFFFFF
    High(p) => Max(p >> 16 & 255, p >> 8 & 255, p & 255)
    Green(p) => (p >> 8 & 255) > 165 && (p >> 8 & 255) - (p >> 16 & 255) > 30
    marks := [], bars := []
    Loop w {
        x := A_Index - 1
        ; the fish line sticks out above and below the track
        if (High(At(x, 0.843)) < 80 && High(At(x, 0.861)) < 80 && High(At(x, 0.879)) < 80)
            Extend(marks, x, 1)
        ; bar rows stay clear of the arrows; curved decorations don't fill all five
        lit := true
        for r in [0.8525, 0.8545, 0.857, 0.8695, 0.8715]
            if !Green(At(x, r)) {
                lit := false
                break
            }
        if lit
            Extend(bars, x, Round(14 * k))
    }
    mark := -1, count := 0, len := 0
    for m in marks
        if (m[2] - m[1] + 1 >= 3 * k && m[2] - m[1] + 1 <= 16 * k)
            mark := (m[1] + m[2]) / 2, count += 1
    for seg in bars
        if (seg[2] - seg[1] > len)
            len := seg[2] - seg[1], mid := (seg[1] + seg[2]) / 2
    if (Ms() - seen > 1000)
        full := 0
    ; remember the bar's width from clear frames, so it can be worked out when covered
    if (len > w * 0.2 && len < w * 0.36) {
        if (Abs(len - cand) > 6 * k)
            cand := len, candAt := Ms()
        if (!full || Ms() - candAt > (cand > full ? 300 : 2500))
            full := cand
    }
    good := full && len > w * 0.04
    if (Ms() - seen > 400)    ; to start, the whole bar must be visible
        good := good && len > w * 0.2 && len < w * 0.36
    ; the 3 zone boxes cover part of the bar: use the thin strip above them and the outer end
    if (good && Abs(len - full) > full * 0.12) {
        top3 := [], big := 0
        Loop w {
            x := A_Index - 1
            if Green(At(x, 0.850))
                Extend(top3, x, Round(16 * k))
        }
        ends := []
        for seg in top3
            if (seg[2] - seg[1] >= 12 * k) {
                ends.Push(seg)
                if (!big || seg[2] - seg[1] > big[2] - big[1])
                    big := seg
            }
        if big
            mid := (big[1] + big[2]) / 2 < w / 2 ? ends[1][1] + full * 0.55 : ends[ends.Length][2] - full * 0.55
        else
            mid := lastBx - wx - left
    }
    if (good && count = 1) {
        lastFx := wx + left + mark, lastBx := wx + left + mid
        lastRow := Round(wy + wh * 0.861), seen := Ms()
    } else if (Ms() - seen > 600)
        return false
    else if good
        lastBx := wx + left + mid    ; line hidden: keep following the bar
    fx := lastFx, bx := lastBx, row := lastRow, rodAt := Ms()
    return true
}
; ---------- any bar color: black or slate marker poking out of a dark track ----------
FindMarker(&fx, &bx, &row) {
    global rodAt
    static seen := 0, lastFx := 0, lastBx := 0, lastRow := 0, full := 0
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    left := Round(ww * 0.299), w := Round(ww * 0.403)
    top := Round(wh * 0.838), h := Round(wh * 0.882) - top
    buf := Grab(wx + left, wy + top, w, h)
    At(x, r) => NumGet(buf, ((Round(wh * r) - top) * w + x) * 4, "uint") & 0xFFFFFF
    High(p) => Max(p >> 16 & 255, p >> 8 & 255, p & 255)
    Low(p) => Min(p >> 16 & 255, p >> 8 & 255, p & 255)
    Dark(p) => High(p) < 30 || (Abs((p >> 16 & 255) - 69) <= 14 && Abs((p >> 8 & 255) - 72) <= 14 && Abs((p & 255) - 90) <= 14)
    Track(p) => High(p) <= 100 && High(p) - Low(p) <= 22
    if (Ms() - seen > 1000)
        full := 0
    marks := [], bars := [], empty := 0
    Loop w {
        x := A_Index - 1
        if (Dark(At(x, 0.840)) && Dark(At(x, 0.861)) && Dark(At(x, 0.879)))
            Extend(marks, x, 1)
        a := Track(At(x, 0.856)), b := Track(At(x, 0.868))
        if (!a && !b)
            Extend(bars, x, Round(40 * k))
        empty += a && b
    }
    mark := -1, count := 0, len := 0
    for m in marks
        if (m[2] - m[1] >= 2 * k && m[2] - m[1] <= 12 * k)
            mark := (m[1] + m[2]) / 2, count += 1
    for seg in bars
        if (seg[2] - seg[1] > len)
            len := seg[2] - seg[1], mid := (seg[1] + seg[2]) / 2
    good := empty > w * 0.2 && len > w * 0.05 && len < w * 0.85
    if (good && count = 1) {
        lastFx := wx + left + mark, lastRow := Round(wy + wh * 0.861)
        if (len >= full * 0.85)
            lastBx := wx + left + mid, full := Max(full, len)
        seen := Ms()
    } else if (Ms() - seen > 600)
        return false
    else if (good && len >= full * 0.85)
        lastBx := wx + left + mid
    fx := lastFx, bx := lastBx, row := lastRow, rodAt := Ms()
    return true
}
; ---------- Lullaby: bar, fish line and the metronome above it ----------
; returns 1 = reading the bar, -1 = metronome seen but bar not readable, 0 = not Lullaby
FindLullaby(&fx, &bx, &row) {
    global rodAt, tapNow, lulAt
    static covered := [false, false, false], lastTap := 0
    static seen := 0, lastFx := 0, lastBx := 0, lastRow := 0
    tapNow := false    ; never carry an old tap over to a later frame
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    left := Round(ww * 0.298), w := Round(ww * 0.404)
    top := Round(wh * 0.8517 - 125 * k), h := Round(wh * 0.89) - top
    buf := Grab(wx + left, wy + top, w, h)
    px(x, y) {    ; x, y inside the Roblox window
        local col := Round(x) - left, line := Round(y) - top
        return (col < 0 || line < 0 || col >= w || line >= h) ? 0x808080 : NumGet(buf, (line * w + col) * 4, "uint") & 0xFFFFFF
    }
    Ring(deg, r) => px(ww * 0.5 + r * k * Sin(deg * 0.0174533), wh * 0.8517 - r * k * Cos(deg * 0.0174533))
    Low(p) => Min(p >> 16 & 255, p >> 8 & 255, p & 255)
    High(p) => Max(p >> 16 & 255, p >> 8 & 255, p & 255)
    black := 0, moon := 0
    for a in [-55, -35, 35, 55]
        black += High(Ring(a, 110)) < 30, moon += Low(Ring(a, 70)) > 170
    need := Ms() - lulAt < 800 ? 2 : 3    ; the pendulum can cover part of the ring
    if (black < need || moon < need)
        return 0
    rodAt := lulAt := Ms()
    ; click once each time the needle arrives on one of the three squares
    for i, a in [-77, 0, 77] {
        white := 0, dark := 0
        Loop 7 {
            r := 102 + A_Index * 2
            Loop 6 {
                p := Ring(a - 7 + A_Index * 2, r)
                white += Low(p) > 225
                dark += High(p) < 150 && High(p) - Low(p) < 30
            }
        }
        on := white >= 2 && dark >= 8
        if (on && !covered[i] && Ms() - lastTap > 250)
            tapNow := true, lastTap := Ms()
        covered[i] := on
    }
    best := 0, start := -1, last := 0, y := wh * 0.86
    Loop w {
        x := left + A_Index - 1
        if (Low(px(x, y)) <= 185)
            continue
        if (start < 0 || x - last > 35 * k)
            start := x
        last := x
        if (last - start > best)
            best := last - start, mid := (start + last) / 2
    }
    if (best < w * 0.3 || best > w * 0.85)
        return Reuse(&fx, &bx, &row, seen, lastFx, lastBx, lastRow)
    Thin(y) {
        local list := [], hits2 := [], seg
        Loop w
            if (High(px(left + A_Index - 1, y)) < 90)
                Extend(list, left + A_Index - 1, 1)
        for seg in list
            if (seg[2] - seg[1] >= 3 * k && seg[2] - seg[1] <= 12 * k)
                hits2.Push((seg[1] + seg[2]) / 2)
        return hits2
    }
    for m in Thin(wh * 0.840)
        for n in Thin(wh * 0.877)
            if (Abs(m - n) <= 4 * k) {
                fx := wx + m, bx := wx + mid, row := Round(wy + y)
                seen := Ms(), lastFx := fx, lastBx := bx, lastRow := row
                return 1
            }
    return Reuse(&fx, &bx, &row, seen, lastFx, lastBx, lastRow)
}
; bar or fish unreadable for a moment: reuse the last reading so taps stay on time
Reuse(&fx, &bx, &row, seen, lastFx, lastBx, lastRow) {
    if (Ms() - seen > 1000)
        return -1
    fx := lastFx, bx := lastBx, row := lastRow
    return 1
}
; one click for the metronome: a fresh press, which then stays held if the bar needs it
Tap() {
    global tappedAt := Ms()
    if st.held {
        Hold(false)
        Sleep 25
    }
    Hold(true)
    Sleep 35
}
; ---------- Migu and Noiseform, measured from real screenshots ----------
FindRods(&fx, &bx, &row) {
    global rodAt
    static lastY := 0
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    left := wx + Round(ww * 0.298), w := Round(ww * 0.404)
    top := wy + Round(wh * 0.80), h := Round(wh * 0.15)
    buf := Grab(left, top, w, h)
    px(x, y) => NumGet(buf, (y * w + x - 1) * 4, "uint") & 0xFFFFFF    ; x starts at 1
    first := Round(24 * k)
    ys := []
    if (lastY >= first && lastY < h - first)
        ys.Push(lastY)
    y := first
    while (y < h - first)
        ys.Push(y), y += 2
    for y in ys {
        warm := 0, orange := [], black := []
        Loop w {
            p := px(A_Index, y), r := p >> 16 & 255, gr := p >> 8 & 255, b := p & 255
            warm += r > 190 && r - b > 30
            if (r > 200 && gr >= 135)
                Extend(orange, A_Index, 12 * k)
            if (r < 40 && gr < 40 && b < 40)
                Extend(black, A_Index, 1)
        }
        found := false
        ; Migu: orange bar on a red track, peach fish line sticking out above and below
        if (warm > w * 0.88) {
            len := 0
            for o in orange
                if (o[2] - o[1] > len)
                    len := o[2] - o[1], mid := (o[1] + o[2]) / 2
            if (len > w * 0.08 && len < w * 0.9) {
                up := Peach(px, w, y - Round(16 * k), k), down := Peach(px, w, y + Round(18 * k), k)
                for m in up
                    for n in down
                        if (!found && Abs(m - n) <= 4 * k)
                            found := true, fx := left + m, bx := left + mid
            }
        }
        ; Noiseform: two black arrows inside the bar, dark fish line with a green glow
        if !found {
            arrows := []
            for a in black
                if (a[2] - a[1] >= 14 * k && a[2] - a[1] <= 32 * k)
                    arrows.Push(a)
            for i, a in arrows {
                for j, b in arrows {
                    if (found || j <= i || b[1] - a[1] < 100 * k || b[1] - a[1] > 160 * k)
                        continue
                    up := Capsule(px, w, y - Round(15 * k), k), down := Capsule(px, w, y + Round(15 * k), k)
                    for m in up
                        for n in down
                            if (!found && Abs(m - n) <= 4 * k)
                                found := true, fx := left + m, bx := left + (a[1] + b[2]) / 2
                }
            }
        }
        if found {
            lastY := y, row := top + y, rodAt := Ms()
            return true
        }
    }
    return false
}
Extend(list, x, join) {
    if (list.Length && x - list[list.Length][2] <= join)
        list[list.Length][2] := x
    else
        list.Push([x, x])
}
Peach(px, w, y, k) {
    found := [], line := []
    Loop w {
        p := px(A_Index, y), r := p >> 16 & 255, gr := p >> 8 & 255, b := p & 255
        if (r > 215 && gr > 150 && gr < 238 && b > 130 && r - b > 20)
            Extend(line, A_Index, 1)
    }
    for s in line
        if (s[2] - s[1] >= 2 * k && s[2] - s[1] <= 10 * k)
            found.Push((s[1] + s[2]) / 2)
    return found
}
Capsule(px, w, y, k) {
    found := [], line := [], side := Round(11 * k)
    Loop w {
        p := px(A_Index, y)
        if ((p >> 16 & 255) < 90 && (p >> 8 & 255) < 90 && (p & 255) < 90)
            Extend(line, A_Index, 1)
    }
    for s in line {
        m := (s[1] + s[2]) // 2
        if (s[2] - s[1] < 3 * k || s[2] - s[1] > 13 * k || m - side < 1 || m + side > w)
            continue
        if (Min(px(m - side, y) >> 8 & 255, px(m + side, y) >> 8 & 255) - (px(m, y) >> 8 & 255) > 18)
            found.Push(m)
    }
    return found
}
FindReel(top, bottom, &fx, &bx, &row) {
    global lockFn, lockAt
    if st.whiteRod    ; a white bar reel was already finished this run, so only look for that
        return FindWhite(&fx, &bx, &row)
    ; once a detector matches this rod, run only that one: much faster, and no jumping between them
    if (lockFn && Ms() - lockAt < 900) {
        found := lockFn.Call(&fx, &bx, &row)
        if found    ; 1 = reading it, -1 = metronome seen but bar unreadable
            lockAt := Ms()
        return found = 1
    }
    for fn in [FindNoise, FindPurple, FindLullaby, FindWhite, FindMarker, FindRods]
        if (found := fn.Call(&fx, &bx, &row)) {
            lockFn := fn, lockAt := Ms()
            return found = 1
        }
    if (rodAt && Ms() - rodAt < 600)    ; don't let another detector jump to a "!" mid-reel
        return false
    if (shapeAt && Ms() - shapeAt < 500)    ; this rod uses the backup, skip the color search
        return FindReelAny(&fx, &bx, &row)
    left := Round(A_ScreenWidth * 0.2), w := Round(A_ScreenWidth * 0.6), h := bottom - top + 1
    buf := Grab(left, top, w, h)
    At(x, y) => NumGet(buf, (y * w + x) * 4, "uint") & 0xFFFFFF
    bars := []
    for b in StrSplit(c.bar, "|")
        bars.Push(Integer(b))
    for text in StrSplit(c.fish, "|") {
        col := Integer(text), y := 0
        while (y + 8 < h) {
            x := 0
            while (x < w) {
                if (!Near(At(x, y), col) || !Near(At(x, y + 8), col)) {
                    x += 3
                    continue
                }
                a := x, z := x
                while (a > 0 && Near(At(a - 1, y), col))
                    a -= 1
                while (z < w - 1 && Near(At(z + 1, y), col))
                    z += 1
                x := z + 3
                if (z - a > 30)    ; too wide to be the fish marker
                    continue
                mark := (a + z) // 2, best := 0, mid := 0
                for off in [4, 10, 16] {
                    if (y + off >= h)
                        break
                    first := -1, last := -1, px := 0, n := 0
                    while (px < w) {
                        p := At(px, y + off)
                        for b in bars
                            if Near(p, b) {
                                if (first < 0 || px - last > 40)
                                    first := px, n := 0
                                last := px, n += 1
                                if (last - first > best && n * 3 >= (last - first) * 0.6 && last - first < w * 0.6)
                                    best := last - first, mid := (first + last) / 2
                                break
                            }
                        px += 3
                    }
                }
                if (best >= 50) {
                    fx := left + mark, bx := left + mid, row := top + y
                    return true
                }
            }
            y += 8
        }
    }
    return FindReelAny(&fx, &bx, &row)
}
; works on any rod colors: thin vertical fish line + a bar lighter than its track
FindReelAny(&fx, &bx, &row) {
    global shapeAt
    static lastT := 0, lastY := 0
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    left := wx + Round(ww * 0.302), w := Round(ww * 0.394)
    top := wy + Round(wh * 0.82), h := Round(wh * 0.08)
    buf := Grab(left, top, w, h)
    k := ww / 1439, gap := Max(Round(10 * k), 4), d := Max(Round(6 * k), 3)
    ys := []
    if (lastY - top >= d && lastY - top < h - d)    ; last good row first, for speed
        ys.Push(lastY - top)
    y := d
    while (y < h - d)
        ys.Push(y), y += 3
    for y in ys {
        if (ReadRow(buf, w, y - d, gap, k, &m1, &a1, &z1) && ReadRow(buf, w, y + d, gap, k, &m2, &a2, &z2)
            && Abs(m1 - m2) <= gap && Abs(a1 - a2) <= gap && Abs(z1 - z2) <= gap
            && HasFrame(wx, ww, top + y)) {
            ; must be seen twice in a row, so scenery doesn't count
            sure := Ms() - lastT < 600 && Abs(top + y - lastY) <= 3 * gap
            lastT := Ms(), lastY := top + y
            fx := left + m1, bx := left + (a1 + z1) / 2, row := top + y
            if sure
                shapeAt := Ms()
            return sure
        }
    }
    return false
}
; the real reel track has a sharp edge at each end, scenery usually doesn't
HasFrame(wx, ww, y) {
    buf := Grab(Round(wx + ww * 0.294), y, Round(ww * 0.41), 1)
    for from in [0, Round(ww * 0.398)] {
        found := false
        Loop Round(ww * 0.012) - 3 {
            i := from + A_Index - 1
            p := NumGet(buf, i * 4, "uint"), q := NumGet(buf, (i + 3) * 4, "uint")
            if (Abs((p >> 16 & 255) - (q >> 16 & 255)) + Abs((p >> 8 & 255) - (q >> 8 & 255)) + Abs((p & 255) - (q & 255)) > 60) {
                found := true
                break
            }
        }
        if !found
            return false
    }
    return true
}
ReadRow(buf, w, y, gap, k, &mark, &a, &z) {
    L := []
    Loop w {
        p := NumGet(buf, (y * w + A_Index - 1) * 4, "uint")
        L.Push(((p >> 16 & 255) * 3 + (p >> 8 & 255) * 6 + (p & 255)) // 10)
    }
    ; fish line: darkest thin spot with lighter pixels on both sides
    mark := 0, dark := 256, x := gap + 1
    while (x <= w - gap) {
        if (L[x] < dark && L[x - gap] - L[x] >= 15 && L[x + gap] - L[x] >= 15)
            mark := x, dark := L[x]
        x += 1
    }
    if !mark
        return false
    count := []
    Loop 256
        count.Push(0)
    for v in L
        count[v + 1] += 1
    lo := -1, hi := 255, total := 0
    for i, n in count {
        total += n
        if (lo < 0 && total >= Round(w * 0.08))
            lo := i - 1
        if (total >= Round(w * 0.92)) {
            hi := i - 1
            break
        }
    }
    if (hi - lo < 18)
        return false
    cut := (lo + hi) / 2, join := Round(30 * k)
    best := 0, start := 0, last := 0
    for x, v in L {
        if (v <= cut)
            continue
        if (!start || x - last > join)
            start := x
        last := x
        if (last - start > best)
            best := last - start, a := start, z := last
    }
    if (best < w * 0.08 || best > w * 0.9)
        return false
    ; bar and track should each be a fairly flat color
    flat := 0
    for v in L
        flat += Abs(v - lo) <= 14 || Abs(v - hi) <= 14
    return flat >= w * 0.8
}
White(p, m := 225) => (p >> 16 & 255) > m && (p >> 8 & 255) > m && (p & 255) > m

Snap() {
    static n := 0
    if !WinExist("Roblox")
        return
    WinGetClientPos &x, &y, &w, &h, "Roblox"
    px := Grab(x, y, w, h), n += 1
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", w, "int", h, "int", w * 4, "int", 0x22009, "ptr", px, "ptr*", &bm := 0)
    clsid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "wstr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "ptr", clsid)
    DllCall("gdiplus\GdipSaveImageToFile", "ptr", bm, "wstr", DATA "\tidex_shots\" A_Now "_" n ".png", "ptr", clsid, "ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bm)
    st.msg := "Recording screenshot " n
    if (n >= 20) {
        SetTimer(Snap, 0)
        n := 0, st.msg := "Screenshots saved in tidex_shots"
    }
}
; opens the backpack and presses the Sell Anywhere button, found by its text
SellAll() {
    if !WinActive("Roblox")
        return false
    Send "``"
    Sleep 800
    done := ClickText("^sell(all|anywhere|inventory|everything|allfish)$")
    if done {
        Sleep 700
        ClickText("^(yes|confirm)$")    ; only if the game asks
        Sleep 700
    } else
        st.msg := "Couldn't find the sell button. Nothing was sold"
    Send "``"
    Sleep 500
    return done
}
ClickText(pattern) {
    try for line in ReadArea(0.05, 0.1, 0.9, 0.85) {
        if RegExMatch(RegExReplace(StrLower(line.Text), "[^a-z]"), pattern) {
            SlowClick(Round(line.x + line.w / 2), Round(line.y + line.h / 2))
            return true
        }
    }
    return false
}
EmotesOpen() {
    if !WinActive("Roblox")
        return false
    try for line in ReadArea(0.05, 0.05, 0.9, 0.9) {
        if RegExMatch(RegExReplace(StrLower(line.Text), "[^a-z]"), "searchemotes")
            return true
    }
    return false
}
; closes the emote wheel with the dancing-person button at the top right
CloseEmotes() {    ; true once the emote wheel is closed
    if !EmotesOpen()
        return true
    Hold(false)
    Loop 4 {
        if !WinActive("Roblox")
            return false
        WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
        k := ww / 1439
        if NavBox(wx, wy, ww, k) {    ; navigation is on: switch it off before clicking
            Send "\"
            st.nav := false
            Sleep 500
        }
        x := wx + ww - Round(210 * k), y := wy + Round(33 * k)
        MouseMove x, y, 0
        DllCall("mouse_event", "uint", 1, "int", 3, "int", 0, "uint", 0, "uptr", 0)
        Sleep 50
        DllCall("mouse_event", "uint", 1, "int", -3, "int", 0, "uint", 0, "uptr", 0)
        Sleep 600
        Click "Down"
        Sleep 100
        Click "Up"
        Sleep 800
        if !EmotesOpen() {
            st.nav := false    ; a click that worked means navigation is off
            return true
        }
        if (A_Index = 2) {    ; still open twice: the box may be on another button
            Send "\"
            Sleep 400
        }
    }
    return false
}
; the white square Roblox draws around the emote button when navigation is on
NavBox(wx, wy, ww, k) {
    White(dx, dy) {
        p := NumGet(Grab(wx + ww - Round(dx * k), wy + Round(dy * k), 1, 1), 0, "uint")
        return Min(p >> 16 & 255, p >> 8 & 255, p & 255) > 235
    }
    ; its four sides are white, and just inside the left side is dark
    return White(232, 33) && White(188, 33) && White(209, 11) && White(209, 54) && !White(223, 33)
}
; finds the SHAKE button by its text, wherever it pops up
ReadShake(&x, &y) {
    static pass := 0
    if !WinActive("Roblox")
        return false
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    ax := wx + Round(ww * 0.08), ay := wy + Round(wh * 0.1), aw := Round(ww * 0.84), ah := Round(wh * 0.75)
    opt := {scale: Min(2, 2500 / aw)}
    ; take turns: the normal picture, then only the white letters (black on white)
    if Mod(++pass, 2)
        opt.monochrome := 200, opt.invertcolors := 1
    try for line in OCR.FromRect(ax, ay, aw, ah, opt).Words {
        if RegExMatch(RegExReplace(StrLower(line.Text), "[^a-z]"), "^.?sha[kx][ec].?$") {
            x := Round(line.x + line.w / 2), y := Round(line.y + line.h / 2)
            return true
        }
    }
    return false
}
; every 3 s: if the mouse was moved, put it back in the middle of Roblox (only while the macro runs)
CenterMouse() {
    if !(st.on && WinActive("Roblox"))
        return
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    cx := wx + ww // 2, cy := wy + wh // 2
    MouseGetPos &x, &y
    if (Abs(x - cx) > 5 || Abs(y - cy) > 5) {
        MouseMove cx, cy, 0
        DllCall("mouse_event", "uint", 1, "int", 1, "int", 1, "uint", 0, "uptr", 0)    ; so Roblox notices
    }
}
ClickAt(x, y) {
    was := Critical("On")    ; don't let the centering move the mouse halfway through a click
    MouseMove x, y, 0
    DllCall("mouse_event", "uint", 1, "int", 1, "int", 1, "uint", 0, "uptr", 0)
    Sleep 30
    Click
    Critical(was)    ; restore, or F3 would stop responding
}

; true only when the hotbar is clearly visible and the rod slot has no white outline
RodPutAway() {
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    k := ww / 1439
    first := ww / 2 - 309.5 * k
    ; the hotbar is showing if the slot numbers 2, 4 and 9 are there
    for slot in [1, 3, 8] {
        buf := Grab(Round(wx + first + slot * 69 * k) + 2, Round(wy + wh - 66 * k), 11, 13)
        n := 0
        Loop 143 {
            p := NumGet(buf, (A_Index - 1) * 4, "uint")
            n += Min(p >> 16 & 255, p >> 8 & 255, p & 255) > 160
        }
        if (n < 6 || n > 35)
            return false
    }
    ; equipped = white border on the sides of the rod's slot (snow above the slot fooled the old check)
    for edge in [0, 67] {
        rows := 0
        Loop 6 {
            buf := Grab(Round(wx + first + ((c.rodSlot - 1) * 69 + edge) * k) - 3, Round(wy + wh - (44 - (A_Index - 1) * 7) * k), 7, 1)
            Loop 7 {
                p := NumGet(buf, (A_Index - 1) * 4, "uint")
                if (Min(p >> 16 & 255, p >> 8 & 255, p & 255) > 230) {
                    rows += 1
                    break
                }
            }
        }
        if (rows >= 4)
            return false
    }
    return true
}
EquipRod() {
    if !RodPutAway()
        return
    Sleep 300
    if !(st.on && WinActive("Roblox") && RodPutAway())    ; check twice before pressing
        return
    st.msg := "Taking out the rod"
    Send c.rodSlot
    Sleep 800
}
; steer the bar: speed is measured over a short time window, so repeated frames don't zero it
Steer(err) {
    static h := [], skipped := false
    t := Ms()
    if (h.Length && t - h[h.Length].t > 150)    ; new reel or lost sight of it
        h := []
    ; ignore a single wild reading (scenery or a flash); accept it if it repeats
    if (h.Length && Abs(err - h[h.Length].e) > 150 && !skipped) {
        skipped := true
        return
    }
    skipped := false
    h.Push({t: t, e: err})
    while (h.Length > 2 && t - h[2].t >= 70)
        h.RemoveAt(1)
    span := t - h[1].t
    speed := span >= 25 ? (err - h[1].e) / span * 1000 : 0
    u := err + c.predict * speed
    ; metronome rod: every press counts as a click, so only Tap() presses. Here we only let go
    if (t - lulAt < 800) {
        if (u < c.dead)
            Hold(false)
        else if (!st.held && t - tappedAt > 1500)    ; no square seen for a while: press anyway
            Tap()
        return
    }
    ; far from the fish: full hold or release. Close: hold part of the time, in proportion
    band := Max(c.dead, 1) * 4
    duty := Min(1, Max(0, 0.5 + u / (2 * band)))
    ; switch as often as once per game frame, spreading holds evenly
    static last := 0, acc := 0
    if (t - last >= 16) {
        last := t, acc += duty
        down := acc >= 0.999
        if down
            acc -= 1
        Hold(down)
    }
}
SaveFrame(file) {
    WinGetClientPos &x, &y, &w, &h, "Roblox"
    shot := Grab(x, y, w, h)
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", w, "int", h, "int", w * 4, "int", 0x22009, "ptr", shot, "ptr*", &bm := 0)
    clsid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "wstr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "ptr", clsid)
    DllCall("gdiplus\GdipSaveImageToFile", "ptr", bm, "wstr", file, "ptr", clsid, "ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bm)
}
; five lines a second in tidex_log.txt, to see what the macro sees
DebugLog(phase, found, err) {
    static last := 0
    if (Ms() - last < 200 && !tapNow)
        return
    last := Ms()
    try FileAppend(Format("{} {} found={} err={} metronome={} square={} held={} detector={} ms={}`n"
        , A_TickCount, phase, found, err, Ms() - lulAt < 800, tapNow, st.held, lockFn ? lockFn.Name : "-", scanMs), DATA "\tidex_log.txt")
}
; ---------- appraising ----------
Picked(name) => InStr("|" c.muts "|", "|" name "|") > 0
TogglePick(name) {
    list := ""
    for m in MUTS
        if (m = name ? !Picked(m) : Picked(m))
            list .= (list = "" ? "" : "|") m
    c.muts := list
    Save()
}
; F4 or the Start Appraise button, standing at the Appraiser with the fish in hand
StartAppraise() {
    MoveOutOfWay()
    if st.appraising
        return
    if (c.muts = "") {
        st.msg := "Pick a mutation on the Appraise tab first"
        SetTimer(PickNotice, -10)
        return
    }
    if !WinExist("Roblox") {
        st.msg := "Roblox isn't open"
        return
    }
    Stop()
    try OCR.FromRect(0, 0, 200, 100)
    catch as err {
        st.msg := "Text reader failed: " SubStr(err.Message, 1, 60)
        return
    }
    WinActivate("Roblox")
    if !WinWaitActive("Roblox", , 2) {
        st.msg := "Couldn't switch to Roblox"
        return
    }
    ZoomReset()
    st.appraising := true, st.rolls := 0, st.state := "Appraising", st.msg := "Appraising. F3 stops"
    SetTimer(AppraiseLoop, -10)
}
; same camera every time: all the way in, then back out. Raise 600 to zoom out more
ZoomReset() {
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    MouseMove wx + ww // 2, wy + wh // 2, 0
    DllCall("mouse_event", "uint", 1, "int", 1, "int", 1, "uint", 0, "uptr", 0)
    Sleep 100
    Send "{i down}"
    Sleep 1000
    Send "{i up}"
    Sleep 100
    Send "{o down}"
    Sleep 600
    Send "{o up}"
    Sleep 500
}
; reads part of the Roblox window (fractions of its size)
; mode 1 = normal, 2 = bigger and gray
ReadArea(fx, fy, fw, fh, mode := 1) {
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    ; whole number zoom keeps letter shapes even
    scale := Min(mode = 1 ? 2 : 3, 2500 / (ww * fw))
    opt := {scale: scale}
    if (mode > 1)
        opt.grayscale := 1
    ; the Windows text reader can fail once in a while, so try up to 3 times
    Loop {
        try return OCR.FromRect(wx + Round(ww * fx), wy + Round(wh * fy), Round(ww * fw), Round(wh * fh), opt).Lines
        catch as err {
            try FileAppend("Read try " A_Index " failed: " Type(err) ": " err.Message " | " err.What " | " err.Extra " (line " err.Line ")`n" err.Stack "`n", DATA "\tidex_appraise.txt")
            if (A_Index >= 3)
                throw err
            Sleep 250
            if (A_Index = 2)
                opt := {scale: 1}    ; last try: plain, smaller picture
        }
    }
}
; finds the dialogue text to click. Returns {kind, x, y} or 0
FindDialogue(&seen) {
    WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
    best := 0, yes := 0, seen := ""
    for line in ReadArea(0.38, 0.42, 0.61, 0.22) {
        seen .= line.Text "`n"
        plain := RegExReplace(StrLower(line.Text), "[^a-z]")
        spot := {x: Round(line.x + line.w / 2), y: Round(line.y + line.h / 2)}
        ; higher up than this is your own speech bubble, not a button
        if (spot.y < wy + wh * 0.43)
            continue
        if (InStr(plain, "appraiseitagain") || InStr(plain, "appraisethisfish"))
            spot.kind := "appraise", best := spot
        else if RegExMatch(plain, "^[il]{0,2}yes[il]{0,2}$")
            spot.kind := "yes", yes := spot
        else if (!yes && RegExMatch(plain, "^[il]{0,2}no$"))    ; "Yes!" sits one line above "No"
            spot.kind := "yes", spot.y -= Round(wh * 0.027), yes := spot
    }
    return best ? best : yes
}
; Roblox can miss an instant click, so move, settle, and hold the button briefly
SlowClick(x, y) {
    MouseMove x + 6, y, 0
    Sleep 30
    MouseMove x, y, 0
    DllCall("mouse_event", "uint", 1, "int", 1, "int", 0, "uint", 0, "uptr", 0)
    DllCall("mouse_event", "uint", 1, "int", -1, "int", 0, "uint", 0, "uptr", 0)
    Sleep 60
    Click "Down"
    Sleep 60
    Click "Up"
}
ClearPicks() {
    c.muts := ""
    Save()
}
; text of the result popup on the right side of the screen
ReadPopup(mode := 1) {
    text := ""
    for line in ReadArea(0.62, 0.65, 0.38, 0.15, mode)
        text .= line.Text "`n"
    return text
}
; the roll is finished when the dialogue options go away and "appraise it again" comes back.
; clicks "Yes!" if the Appraiser asks first. "" = no result
NewResult(old, &seen) {
    empty := 0, gone := false, saidYes := false
    latest := "", latestAt := 0    ; backup: a popup with new numbers
    start := A_TickCount, end := start + 7000
    while (st.appraising && A_TickCount < end) {
        Sleep 30
        spot := FindDialogue(&seen)
        if !spot {
            if (++empty >= 2)
                gone := true
        } else {
            empty := 0
            if (spot.kind = "yes" && !saidYes && WinActive("Roblox")) {
                st.msg := "Clicking Yes"
                Sleep 30
                SlowClick(spot.x, spot.y)
                saidYes := true, gone := false, start := A_TickCount, end := start + 6000
                continue
            }
            if (spot.kind = "appraise" && gone)
                break
        }
        ; the popup fades after a few seconds, so catch it while it's up
        text := ReadPopup()
        if (InStr(text, "Apprais") && ResultKey(text) != ResultKey(old)) {
            if !latestAt
                latestAt := A_TickCount
            latest := text
        }
        if (latestAt && A_TickCount - latestAt > 1500)    ; options not seen, but the result is in
            break
        if (!gone && !latestAt && A_TickCount - start > 3000)    ; the click didn't register
            break
    }
    if !st.appraising
        return ""
    for mode in [1, 2] {
        text := ReadPopup(mode)
        if (InStr(text, "Apprais") && (gone || ResultKey(text) != ResultKey(old)))
            return text
    }
    if (latest = "") {
        ; keep what it saw, to find out why
        try FileAppend("No result. options went away=" gone " clicked yes=" saidYes "`nPopup area read as:`n" text "`n", DATA "\tidex_appraise.txt")
        try SaveFrame(DATA "\tidex_appraise.png")
    }
    return latest
}
ResultKey(text) => RegExReplace(text, "[^0-9]")    ; the weight changes every time
; number of letters that differ between two words
Differ(a, b) {
    a := StrLower(a), b := StrLower(b), prev := []
    Loop StrLen(b) + 1
        prev.Push(A_Index - 1)
    Loop Parse a {
        ch := A_LoopField, cur := [prev[1] + 1]
        Loop Parse b
            cur.Push(Min(cur[A_Index] + 1, prev[A_Index + 1] + 1, prev[A_Index] + (ch != A_LoopField)))
        prev := cur
    }
    return prev[prev.Length]
}
HasName(text, name) => RegExMatch(text, "i)\b" name "\b") || (StrLen(name) >= 8 && InStr(RegExReplace(text, "i)[^a-z]"), name))
; returns the picked mutation in the popup text, or "". unread = a mutation line with no name we know
CheckResult(text, &unread) {
    found := "", unread := false
    lines := StrSplit(text, "`n")
    for i, line in lines {
        if InStr(line, "Removed")
            continue
        for name in ["Shiny", "Sparkling", "Alpha", "Big", "Giant"]
            if (Picked(name) && HasName(line, name))
                found := name
        if !InStr(line, "Mutation")
            continue
        part := line, known := false
        for name in MUTS
            known := known || HasName(part, name)
        ; the popup can wrap the name onto the next line
        if (!known && i < lines.Length && !RegExMatch(lines[i + 1], "i)Removed|Mutation|Weight"))
            part .= " " lines[i + 1]
        known := false
        for name in MUTS
            if HasName(part, name) {
                known := true
                if Picked(name)
                    found := name
            }
        if known
            continue
        unread := true
        ; misread by a letter or two? still count it if it's close to one you picked
        pos := InStr(part, "Mutation") + 8
        while (pos := RegExMatch(part, "i)[a-z]{4,}", &word, pos)) {
            pos += StrLen(word[0])
            if RegExMatch(word[0], "i)^(changed|added|appraiser|weight)$")
                continue
            for name in MUTS
                if (Picked(name) && Differ(word[0], name) <= (StrLen(name) > 5 ? 2 : 1))
                    found := name
        }
    }
    return found
}
AppraiseLoop() {
    why := "Reached the roll limit", misses := 0
    try FileDelete(DATA "\tidex_appraise.txt")
    try {
        while (st.appraising && (c.untilMut || st.rolls < c.maxRolls)) {
            ; 1. get the dialogue up and click it
            old := ReadPopup(), clicked := false, seen := ""
            pressed := st.rolls ? A_TickCount : 0    ; between rolls, let her finish talking before E
            end := A_TickCount + 12000
            while (st.appraising && !clicked && A_TickCount < end) {
                if !WinActive("Roblox") {
                    why := "Stopped: Roblox lost focus"
                    break 2
                }
                spot := FindDialogue(&seen)
                if spot {
                    Sleep 200
                    spot := FindDialogue(&seen) || spot
                    SlowClick(spot.x, spot.y)
                    clicked := true    ; a "Yes!" already waiting counts too
                } else if (A_TickCount - pressed > (Trim(seen, " `t`r`n") = "" ? 1200 : 4000)) {
                    st.msg := "Pressing E"
                    Send "{e down}"
                    Sleep 150
                    Send "{e up}"
                    pressed := A_TickCount
                    Sleep 500
                } else
                    Sleep 80
            }
            if !st.appraising
                return
            if !clicked {
                why := "Couldn't find the appraise text"
                try FileAppend("Dialogue area read as:`n" seen, DATA "\tidex_appraise.txt")
                break
            }
            st.rolls += 1, st.totalRolls += 1
            st.msg := "Roll " st.rolls (c.untilMut ? "" : " of " c.maxRolls) ". Reading result..."
            ; 2. wait for the result, answering a "Yes!" if one comes up
            text := NewResult(old, &seen)
            if !st.appraising
                return
            if (text = "") {
                try FileAppend("Roll " st.rolls ": no result. Dialogue area read as:`n" seen, DATA "\tidex_appraise.txt")
                if (++misses < 3)
                    continue
                why := "Stopped: no result 3 times in a row"
                break
            }
            misses := 0
            try FileAppend("Roll " st.rolls "`n" text "`n", DATA "\tidex_appraise.txt")
            ; 3. did we get one of the picked mutations?
            found := CheckResult(text, &unread)
            ; read it again a different way before rolling over it
            if (found = "") {
                again := ReadPopup(2)
                if InStr(again, "Apprais") {
                    try FileAppend("Second look`n" again, DATA "\tidex_appraise.txt")
                    found := CheckResult(again, &unread)
                }
            }
            if (found != "") {
                why := "Got " found "!"
                st.hits += 1, st.last := found
                break
            }
            Sleep 50
        }
    } catch as err {
        why := "Error: " SubStr(err.Message, 1, 60)
        try FileAppend(Type(err) ": " err.Message " | " err.What " | " err.Extra " (line " err.Line ")`n" err.Stack "`n", DATA "\tidex_appraise.txt")
    }
    if st.appraising
        st.appraising := false, st.state := "Idle", st.msg := why
}

; ---------- fishing loop ----------
MacroLoop() {
    global tapNow, lockFn
    st.busy := true
    phase := "cast", since := A_TickCount, seen := 0, row := 0, reelStart := 0, saved := false
    lowered := !c.lowGfx || c.gfxSet, tick := A_TickCount
    lastGood := Ms()
    while st.on {
        scanAt := Ms()
        if !WinActive("Roblox") {
            Hold(false), st.state := "Paused"
            Sleep 200
            tick := since := A_TickCount, seen := Ms()
            continue
        }
        now := A_TickCount, st.secs += (now - tick) / 1000, tick := now
        if !lowered {
            st.state := "Setting up", st.msg := "Lowering graphics"
            SetKeyDelay 50, 60
            Send "{Shift down}"
            Sleep 300
            Loop 10 {
                if !(st.on && WinActive("Roblox"))
                    break
                Send "{F10}"
                Sleep 250
                if (A_Index = 10)
                    c.gfxSet := 1
            }
            Send "{Shift up}"
            Sleep 200
            Send "{Shift}"
            SetKeyDelay -1, 35
            Sleep 300
            Save()
            lowered := true, since := A_TickCount
            continue
        }
        ; self-reset: stuck with no reel for 60 s, or "reeling" for 3 minutes, means start over
        if (phase != "reel")
            reelStart := Ms(), stuckReel := 0
        else
            lastGood := Ms(), stuckReel := Ms() - reelStart
        if (c.autoCast && (Ms() - lastGood > 60000 || stuckReel > 180000)) {
            Hold(false)
            CloseEmotes()
            if st.nav {
                Send "\"
                st.nav := false
                Sleep 300
            }
            phase := "cast", row := 0, lockFn := 0, st.whiteRod := false, lastGood := Ms()
            st.msg := "Got stuck. Starting over"
            continue
        }
        if (c.autoShake && c.useEnter && !st.nav) {
            Send "\"
            st.nav := true
        }
        top := row ? row - 2 : Round(A_ScreenHeight * 0.65)
        bottom := row ? row + 20 : Round(A_ScreenHeight * 0.95)
        before := Ms()
        static entAt := 0, fakeUntil := 0, checkAt := 0, stillX := 0, stillB := 0, stillAt := 0
        found := c.autoReel && Ms() > fakeUntil && FindReel(top, bottom, &fx, &bx, &y)
        if found {
            ; in a real reel the bar keeps moving even when the fish sits still
            if (Abs(fx - stillX) > 4 || Abs(bx - stillB) > 4)
                stillX := fx, stillB := bx, stillAt := Ms()
            ; a new reel starts right away. Only a frozen one is checked for a SHAKE button
            if (c.autoShake && Ms() - stillAt > 1200 && Ms() - checkAt > 1500) {
                checkAt := Ms()
                if ReadShake(&sx, &sy) {
                    found := false, fakeUntil := Ms() + 2000, phase := "wait", row := 0
                    lockFn := 0
                    Hold(false)
                }
            }
        }
        global scanMs := Round(Ms() - before)
        DebugLog(phase, found, found ? Round(fx - bx) : "-")
        if found {
            if !row
                row := y
            if (phase != "reel")
                reelStart := Ms()
            phase := "reel", seen := Ms()
            st.state := "Reeling", st.msg := "Keeping the bar on the fish"
            Steer(fx - bx)
            if (tapNow && seen - reelStart > 700)    ; early taps are ignored by the game
                Tap()
            tapNow := false
            Sleep 1
            continue
        }
        ; metronome on screen but bar unreadable: still click on the squares
        if (c.autoReel && Ms() > fakeUntil && Ms() - lulAt < 300) {
            if (phase != "reel")
                phase := "reel", reelStart := Ms(), saved := false
            seen := Ms()
            st.state := "Reeling", st.msg := "Clicking the squares (can't read the bar)"
            if (tapNow && seen - reelStart > 700) {
                Tap()
                Sleep 130
                Hold(false)
            }
            tapNow := false
            if (!saved && seen - reelStart > 1500)    ; keep a picture of what it could not read
                saved := true, SaveFrame(DATA "\tidex_fail.png")
            Sleep 1
            continue
        }
        if (phase = "reel") {
            if (Ms() - seen > 250)
                Hold(false)
            if (Ms() - seen < 1000) {
                Sleep 10
                continue
            }
            if (seen - reelStart < 1500) {    ; a blip, not a reel: keep shaking
                phase := "wait", row := 0
                since := A_TickCount - Max(c.timeout - 10, 0) * 1000    ; recast in 10 s if nothing shows
                continue
            }
            st.reels += 1
            st.whiteRod := lockFn = FindWhite
            phase := "cast", row := 0
            Sleep 1000
            if (c.autoSell && Mod(st.reels, c.sellEvery) = 0 && st.on) {
                st.state := "Selling"
                if SellAll()
                    st.sold += 1
            }
            continue
        }
        if (phase = "cast") {
            st.state := "Casting"
            Sleep c.castDelay * 1000
            if !CloseEmotes() {    ; never start fishing with the wheel open
                st.msg := "Waiting for the emote menu to close"
                Sleep 1000
                continue
            }
            EquipRod()
            if (c.autoCast && st.on && WinActive("Roblox")) {
                ; middle of the Roblox window, with a tiny nudge so the game notices the mouse moved
                WinGetClientPos &wx, &wy, &ww, &wh, "Roblox"
                MouseMove wx + ww // 2, wy + wh // 2, 0
                DllCall("mouse_event", "uint", 1, "int", 1, "int", 0, "uint", 0, "uptr", 0)
                Sleep 30
                DllCall("mouse_event", "uint", 1, "int", -1, "int", 0, "uint", 0, "uptr", 0)
                Sleep 150
                Hold(true)
                Sleep c.castHold * 1000
                Hold(false)
                st.casts += 1
                Sleep 200    ; rods with no shake start the minigame right away
            }
            phase := "wait", since := A_TickCount
            continue
        }
        ; hold "Shaking" for a moment so the status doesn't flicker
        if (st.state = "Shaking" && A_TickCount - since < 1500)
            st.msg := "Clicking SHAKE"
        else
            st.state := "Waiting", st.msg := "Waiting for a bite"
        ; Enter is only pressed while SHAKE is really on screen, so it can't hit other buttons
        static readAt := 0, shakeAt := -9999, emoteAt := 0
        if (c.autoShake && c.useEnter) {
            if (Ms() - readAt > 400) {
                readAt := Ms()
                if ReadShake(&sx, &sy)
                    shakeAt := Ms(), since := A_TickCount, st.state := "Shaking"
            }
            if (Ms() - shakeAt < 1000 && Ms() - entAt > 200 && WinActive("Roblox")) {
                entAt := Ms()
                Send "{Enter}"
            }
        }
        ; if the emote menu popped up, close it
        if (Ms() - emoteAt > 2000) {
            emoteAt := Ms()
            CloseEmotes()
        }
        ; no minigame this scan, so handle a shake if the rod has one
        look := c.autoShake && !c.useEnter
        static lastX := 0, lastY := 0, same := 0
        if (look && ReadShake(&x, &y) && st.on && WinActive("Roblox")) {
            same := (Abs(x - lastX) < 15 && Abs(y - lastY) < 15) ? same + 1 : 0
            lastX := x, lastY := y
        } else
            x := 0
        if (x && same < 3) {
            st.state := "Shaking"
            ClickAt(x, y)
            st.shakes += 1, since := A_TickCount
            Sleep 150    ; let the old button vanish so it isn't clicked twice
        }
        if (c.autoCast && A_TickCount - since > c.timeout * 1000)
            phase := "cast"
        Sleep Max(10, Round(60 - (Ms() - scanAt)))    ; one scan every 0.06 s
    }
    Hold(false)
    st.state := "Idle", st.busy := false
}

; ---------- drawing (1080x638 grid, smoothed by GDI+) ----------
Brush(col) {
    DllCall("gdiplus\GdipCreateSolidFill", "uint", 0xFF000000 | col, "ptr*", &br := 0)
    return br
}
Box(x, y, w, h, col, r := 12) {
    DllCall("gdiplus\GdipCreatePath", "int", 0, "ptr*", &path := 0)
    d := r * 2
    for a in [[x, y, 180], [x+w-d, y, 270], [x+w-d, y+h-d, 0], [x, y+h-d, 90]]
        DllCall("gdiplus\GdipAddPathArc", "ptr", path, "float", a[1], "float", a[2], "float", d, "float", d, "float", a[3], "float", 90)
    DllCall("gdiplus\GdipClosePathFigure", "ptr", path)
    br := Brush(col)
    DllCall("gdiplus\GdipFillPath", "ptr", g, "ptr", br, "ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
    DllCall("gdiplus\GdipDeletePath", "ptr", path)
}
Dot(x, y, r, col) => Box(x - r, y - r, r * 2, r * 2, col, r)
Points(a) {
    buf := Buffer(a.Length * 4)
    for v in a
        NumPut("float", v, buf, (A_Index - 1) * 4)
    return buf
}
Poly(a, col, tension := 0) {
    br := Brush(col)
    DllCall("gdiplus\GdipFillClosedCurve2", "ptr", g, "ptr", br, "ptr", Points(a), "int", a.Length // 2, "float", tension, "int", 0)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
}
Stroke(a, col, width, tension := 0) {
    DllCall("gdiplus\GdipCreatePen1", "uint", 0xFF000000 | col, "float", width, "int", 2, "ptr*", &pn := 0)
    DllCall("gdiplus\GdipDrawCurve2", "ptr", g, "ptr", pn, "ptr", Points(a), "int", a.Length // 2, "float", tension)
    DllCall("gdiplus\GdipDeletePen", "ptr", pn)
}
Txt(x, y, str, size := 21, col := 0xF1EEFC, align := 0, bold := 0, wrap := 0) {
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "wstr", "Segoe UI", "ptr", 0, "ptr*", &fam := 0)
    DllCall("gdiplus\GdipCreateFont", "ptr", fam, "float", Max(Round(size*SC), Round(11*A_ScreenDPI/96)), "int", bold, "int", 2, "ptr*", &fnt := 0)
    DllCall("gdiplus\GdipCreateStringFormat", "int", 0, "int", 0, "ptr*", &fmt := 0)
    DllCall("gdiplus\GdipSetStringFormatAlign", "ptr", fmt, "int", align)
    bw := wrap ? wrap : 800, bh := wrap ? 110 : 70
    left := align = 0 ? x : align = 1 ? x - bw / 2 : x - bw
    rc := Points([Round(left*SC), Round((wrap ? y : y - bh / 2)*SC), bw*SC, bh*SC])
    DllCall("gdiplus\GdipResetWorldTransform", "ptr", g)
    if !wrap
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "ptr", fmt, "int", 1)
    br := Brush(col)
    DllCall("gdiplus\GdipDrawString", "ptr", g, "wstr", String(str), "int", -1, "ptr", fnt, "ptr", rc, "ptr", fmt, "ptr", br)
    DllCall("gdiplus\GdipScaleWorldTransform", "ptr", g, "float", SC, "float", SC, "int", 0)
    DllCall("gdiplus\GdipDeleteBrush", "ptr", br)
    DllCall("gdiplus\GdipDeleteStringFormat", "ptr", fmt)
    DllCall("gdiplus\GdipDeleteFont", "ptr", fnt)
    DllCall("gdiplus\GdipDeleteFontFamily", "ptr", fam)
}

Icon(name, x, y, bg, col := 0xF1EEFC) {
    if (name = "Home") {
        Poly([x-18,y-1, x,y-17, x+18,y-1, x+13,y-1, x+13,y+16, x+4,y+16, x+4,y+5, x-4,y+5, x-4,y+16, x-13,y+16, x-13,y-1], col)
    } else if (name = "Stats") {
        for h in [18, 32, 25]
            Box(x-16+(A_Index-1)*12, y+16-h, 8, h, col, 2)
    } else if (name = "Info") {
        Dot(x, y, 17, col), Dot(x, y-8, 3, bg), Box(x-2.5, y-2, 5, 12, bg, 2)
    } else if (name = "Auto Sell") {
        Stroke([x-16,y-13, x-10,y-13, x-5,y+6, x+11,y+6, x+16,y-7, x-8,y-7], col, 4)
        Dot(x-4, y+13, 3.5, col), Dot(x+10, y+13, 3.5, col)
    } else if (name = "Auto Shake") {
        Dot(x, y, 15, col), Dot(x, y, 10, bg), Dot(x, y, 5, col)
    } else if (name = "Appraise") {
        star := []
        Loop 10 {
            ang := (A_Index - 1) * 0.628319 - 1.570796, r := Mod(A_Index, 2) ? 18 : 8
            star.Push(x + r * Cos(ang), y + r * Sin(ang))
        }
        Poly(star, col)
    } else {    ; gear, for Settings and the other panels
        teeth := []    ; 8 flat-topped teeth around a round hole
        Loop 8 {
            mid := (A_Index - 1) * 0.785398
            for p in [[-0.30, 12], [-0.17, 17], [0.17, 17], [0.30, 12]]
                teeth.Push(x + p[2] * Cos(mid + p[1]), y + p[2] * Sin(mid + p[1]))
        }
        Poly(teeth, col)
        Dot(x, y, 5.5, bg)
    }
}

; TideX logo: a fish riding two waves, on a 100x100 tile
Logo(x, y, k) {
    At(a) {
        out := []
        for v in a
            out.Push((Mod(A_Index, 2) ? x : y) + v * k)
        return out
    }
    Box(x, y, 100*k, 100*k, 0x7442F5, 24*k)
    Poly(At([18,42, 34,27, 56,27, 70,39, 86,24, 82,42, 86,60, 70,46, 56,57, 34,57]), 0xFFFFFF, 0.35)
    Dot(x + 34*k, y + 38*k, 4*k, 0x4B27B8)
    Stroke(At([14,70, 32,63, 50,71, 68,78, 86,69]), 0xFFFFFF, 6*k, 0.5)
    Stroke(At([22,84, 38,79, 52,85, 66,89, 78,84]), 0xC9B5FF, 5*k, 0.5)
}
SetIcon() {
    global g
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", 64, "int", 64, "int", 0, "int", 0x26200A, "ptr", 0, "ptr*", &bm := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", bm, "ptr*", &gr := 0)
    g := gr
    DllCall("gdiplus\GdipSetSmoothingMode", "ptr", g, "int", 4)
    Logo(0, 0, 0.64)
    DllCall("gdiplus\GdipCreateHICONFromBitmap", "ptr", bm, "ptr*", &icon := 0)
    TraySetIcon("HICON:*" icon)
    for which in [0, 1]    ; small and big window icon
        DllCall("SendMessage", "ptr", win.Hwnd, "uint", 0x80, "ptr", which, "ptr", icon)
    DllCall("gdiplus\GdipDeleteGraphics", "ptr", g)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bm)
}

Hit(x, y, w, h, fn) => hits.Push([x*SC, y*SC, (x+w)*SC, (y+h)*SC, fn])
Press(wParam, lParam, msg, hwnd) {
    global shown
    if ((st.on || st.appraising) && !GetKeyState("LButton", "P"))    ; the macro's own click
        return
    if (hwnd = search.Hwnd)    ; let the search box handle its own clicks
        return
    x := lParam & 0xFFFF, y := lParam >> 16 & 0xFFFF
    for h in hits
        if (x >= h[1] && x <= h[3] && y >= h[2] && y <= h[4]) {
            h[5].Call()
            shown := ""
            Draw()
            return
        }
    if (y < 108 * SC)
        PostMessage(0xA1, 2, 0, , "ahk_id " win.Hwnd)
}
Go(name) {
    global page := name
}
Flip(key) {
    c.%key% := !c.%key%
    if (key = "autoSell" && c.autoSell)
        SetTimer(SellNotice, -10)
    if (key = "lowGfx")
        c.gfxSet := 0
    if (key = "onTop")
        win.Opt((c.onTop ? "+" : "-") "AlwaysOnTop"), HideFromMacro()
    Save()
}
SellNotice() {
    win.Opt("+OwnDialogs")
    MsgBox("Auto Sell needs the Sell Anywhere gamepass.", "TideX", "Icon!")
}
PickNotice() {
    win.Opt("+OwnDialogs")
    MsgBox("Click at least one mutation on the Appraise tab before you start.", "TideX", "Icon!")
}
Bump(key, d, lo, hi) {
    c.%key% := Round(Min(hi, Max(lo, c.%key% + d)), 2)
    Save()
}
Check(x, y, label, key) {
    Box(x, y-15, 30, 30, 0x7442F5, 7)
    if c.%key%
        Stroke([x+7, y, x+13, y+6, x+23, y-7], 0xFFFFFF, 3.5)
    else
        Box(x+3, y-12, 24, 24, 0x171426, 5)
    Txt(x+45, y, label)
    Hit(x, y-18, 220, 36, Flip.Bind(key))
}
Stepper(x, y, label, key, step, lo, hi, gap := 145) {
    Txt(x, y, label)
    Box(x+gap, y-20, 110, 40, 0x100E1A, 9)
    Txt(x+gap+55, y, Format("{:g}", c.%key%), 21, 0xF1EEFC, 1)
    for d in [-step, step] {
        bx := x + gap + 122 + (A_Index - 1) * 46
        Box(bx, y-20, 38, 40, 0x292540, 9)
        Txt(bx+19, y-2, d < 0 ? "−" : "+", 26, 0xF1EEFC, 1)
        Hit(bx, y-20, 38, 40, Bump.Bind(key, d, lo, hi))
    }
}
Panel(y, h, title) {
    Box(232, y, 535, h, 0x171426)
    Icon(title, 264, y+26, 0x171426, 0x7442F5)
    Txt(294, y+26, title, 23, , , 1)
}

HideFromMacro() {    ; 0x11 = left out of screen captures
    DllCall("SetWindowDisplayAffinity", "ptr", win.Hwnd, "uint", c.onTop ? 0x11 : 0)
}
; if TideX covers the middle of the screen, where the macro clicks, move it to the corner
MoveOutOfWay() {
    if !c.onTop
        return
    WinGetPos &x, &y, &w, &h, win.Hwnd
    mx := A_ScreenWidth // 2, my := A_ScreenHeight // 2
    if (mx >= x && mx <= x + w && my >= y && my <= y + h)
        win.Move(0, 0)
}
CopyLog() {
    text := ""
    for name in ["tidex_error.txt", "tidex_appraise.txt"]
        try text .= "--- " name " ---`n" FileRead(DATA "\" name) "`n"
    if (text = "")
        st.msg := "No errors logged yet"
    else
        A_Clipboard := text, st.msg := "Log copied. Paste it with Ctrl+V"
}
CheckForUpdate() {
    if (UPDATE_URL = "" || A_IsCompiled)
        return
    temp := DATA "\update.tmp"
    try {
        Download(UPDATE_URL "version.txt?t=" A_Now, temp)
        latest := Trim(FileRead(temp, "UTF-8"), " `t`r`n")
        if !(RegExMatch(latest, "^\d+(\.\d+)*$") && VerCompare(latest, VERSION) > 0)
            return
        win.Opt("+OwnDialogs")
        if (MsgBox("A new version of TideX is available (v" latest "). You have v" VERSION ".`n`nUpdate now?", "TideX update", "YesNo Iconi") != "Yes")
            return
        Stop()
        Download(UPDATE_URL "TideX.ahk?t=" A_Now, temp)
        code := FileRead(temp, "UTF-8")
        ; only replace the macro if the download really is the new TideX
        if !(InStr(code, "#Requires AutoHotkey") && InStr(code, 'VERSION := "' latest '"'))
            throw Error("bad download")
        FileCopy(A_ScriptFullPath, DATA "\TideX_backup.ahk", 1)
        FileCopy(temp, A_ScriptFullPath, 1)
        Reload()
    } catch as err {
        st.msg := "Couldn't check for updates"
    }
}
ResetStats() {
    st.secs := 0, st.casts := 0, st.reels := 0, st.shakes := 0
    st.sold := 0, st.totalRolls := 0, st.hits := 0, st.last := "-"
}

Draw() {
    global g, shown, hits
    sig := page search.Value st.on st.state st.msg st.reels st.shakes st.casts (st.state = "Reeling" ? "" : Floor(st.secs)) FileExist(IMG) c.muts c.maxRolls c.untilMut st.sold st.totalRolls st.hits st.last
    if (sig = shown)
        return
    shown := sig, hits := []
    search.Visible := page = "Appraise"
    w := Round(1080*SC), h := Round(638*SC)
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", w, "int", h, "int", 0, "int", 0x26200A, "ptr", 0, "ptr*", &bm := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", bm, "ptr*", &gr := 0)
    g := gr
    DllCall("gdiplus\GdipSetSmoothingMode", "ptr", g, "int", 4)
    DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", g, "int", 5)
    DllCall("gdiplus\GdipSetPixelOffsetMode", "ptr", g, "int", 2)
    DllCall("gdiplus\GdipScaleWorldTransform", "ptr", g, "float", SC, "float", SC, "int", 0)
    DllCall("gdiplus\GdipGraphicsClear", "ptr", g, "uint", 0xFF100E1A)

    Box(-20, -20, 1120, 128, 0x0D0B16)
    Stroke([0, 108, 1080, 108], 0x302B4A, 1.5)
    Logo(30, 12, 0.85)
    Txt(140, 40, "TideX", 46, , , 1)
    Txt(143, 80, "Auto Fish  •  Auto Sell  •  More!", 21, 0xA9A4C0)
    Stroke([968, 28, 990, 28], 0xF1EEFC, 3)
    Stroke([1040, 18, 1060, 38], 0xF1EEFC, 3)
    Stroke([1060, 18, 1040, 38], 0xF1EEFC, 3)
    Hit(955, 8, 48, 40, (*) => win.Minimize())
    Hit(1026, 8, 48, 40, (*) => ExitApp())

    Box(7, 125, 201, 255, 0x171426)
    for name in ["Home", "Appraise", "Stats", "Info", "Settings"] {
        y := 125 + (A_Index - 1) * 51
        if (name = page)
            Box(7, y, 201, 50, 0x7442F5)
        Icon(name, 45, y+25, name = page ? 0x7442F5 : 0x171426)
        Txt(75, y+25, name, 23)
        Hit(7, y, 201, 50, Go.Bind(name))
    }
    Stroke([35,500, 105,450, 165,425, 180,440, 152,500], 0xA9A4C0, 2.5, 0.5)
    Dot(152, 500, 9, 0xA9A4C0)
    Txt(105, 540, "TideX", 46, , 1, 1)
    for y in [578, 602]
        Stroke([10,y, 45,y-9, 80,y, 115,y+9, 150,y, 205,y-6], 0x4B27B8, 4, 0.5)

    if (page = "Home") {
        Box(232, 128, 535, 80, st.on ? 0x4B27B8 : 0x7442F5, 14)
        if st.on
            Box(380, 152, 32, 32, 0xF1EEFC, 4)
        else
            Poly([372,145, 414,168, 372,191], 0xF1EEFC)
        Txt(438, 168, st.on ? "Stop Macro" : "Start Macro", 38, , , 1)
        Hit(232, 128, 535, 80, (*) => st.on ? Stop() : Start())
        Panel(218, 144, "Auto Fishing")
        Check(252, 292, "Auto Cast", "autoCast")
        Check(487, 292, "Auto Reel", "autoReel")
        Stepper(252, 338, "Cast Delay (s):", "castDelay", 0.1, 0, 5, 165)
        Panel(370, 108, "Auto Sell")
        Check(252, 446, "Auto Sell Fish", "autoSell")
        Stepper(483, 446, "Every:", "sellEvery", 5, 5, 200, 72)
        Panel(486, 105, "Auto Shake")
        Check(252, 562, "Click SHAKE button", "autoShake")
        Check(530, 562, "Use Enter key", "useEnter")
    } else if (page = "Settings") {
        Panel(128, 463, "Settings")
        rows := [["Cast hold (s)","castHold",0.1,0.1,2], ["Recast after (s)","timeout",5,10,120]
            , ["Shake variation","shakeVar",5,10,150], ["Color tolerance","tol",2,2,40]
            , ["Reel prediction","predict",0.02,0,0.5], ["Reel deadzone","dead",1,0,40]]
        for r in rows
            Stepper(252, 190 + (A_Index - 1) * 50, r[1], r[2], r[3], r[4], r[5], 240)
        Check(252, 505, "Lower graphics on start", "lowGfx")
        Check(252, 555, "Always on top", "onTop")
    } else if (page = "Stats") {
        Panel(128, 463, "This session")
        Box(682, 139, 72, 31, 0x292540, 8)
        Txt(718, 154, "Reset", 16, 0xF1EEFC, 1)
        Hit(682, 139, 72, 31, ResetStats)
        t := Floor(st.secs)
        stats := [["Time fishing", Format("{:02}:{:02}:{:02}", t // 3600, Mod(t // 60, 60), Mod(t, 60))]
            , ["Casts", st.casts], ["Reels finished", st.reels]
            , ["Reels per hour", t ? Round(st.reels * 3600 / t) : 0]
            , ["Reels per cast", st.casts ? Round(st.reels * 100 / st.casts) "%" : "-"]
            , ["Shake clicks", st.shakes], ["Times sold", st.sold], ["Appraise rolls", st.totalRolls]
            , ["Mutations found", st.hits], ["Last found", st.last]]
        for item in stats {
            bx := 244 + Mod(A_Index - 1, 2) * 260, by := 178 + ((A_Index - 1) // 2) * 81
            Box(bx, by, 251, 74, 0x100E1A, 10)
            Txt(bx+16, by+21, item[1], 18, 0xA9A4C0)
            Txt(bx+16, by+52, item[2], 28, 0xF1EEFC, 0, 1)
        }
    } else if (page = "Appraise") {
        ; this page uses the full width, so the status box is hidden here
        Box(232, 128, 835, 378, 0x171426)
        Icon("Stop when I get", 264, 154, 0x171426, 0x7442F5)
        Txt(294, 154, "Stop when I get", 23, , , 1)
        count := 0
        for name in MUTS
            count += Picked(name)
        Txt(970, 154, count " picked", 18, 0xA9A4C0, 2)
        Box(984, 139, 68, 31, 0x292540, 8)
        Txt(1018, 154, "Clear", 16, 0xF1EEFC, 1)
        Hit(984, 139, 68, 31, ClearPicks)
        names := ""
        for name in MUTS
            if (search.Value = "" || InStr(name, Trim(search.Value)))
                names .= (names = "" ? "" : "`n") name
        if (names = "")
            Txt(649, 320, "No mutation matches that", 21, 0xA9A4C0, 1)
        for name in StrSplit(Sort(names), "`n") {    ; A to Z, down each column
            px := 244 + ((A_Index - 1) // 9) * 163, py := 178 + Mod(A_Index - 1, 9) * 36
            on := Picked(name)
            Box(px, py, 159, 31, on ? 0x7442F5 : 0x231F38, 8)
            Txt(px+80, py+15, name, 17, on ? 0xFFFFFF : 0xA9A4C0, 1)
            Hit(px, py, 159, 31, TogglePick.Bind(name))
        }
        Box(232, 514, 835, 77, 0x171426)
        if c.untilMut
            Txt(252, 552, "No roll limit. F3 stops.", 21, 0x9A74FF)
        else
            Stepper(252, 552, "Max rolls:", "maxRolls", 5, 5, 500, 125)
        Check(610, 552, "Until mutation", "untilMut")
        Box(880, 531, 170, 42, 0x7442F5, 10)
        Txt(965, 552, "Start (F4)", 22, 0xFFFFFF, 1, 1)
        Hit(880, 531, 170, 42, StartAppraise)
    } else {
        Panel(128, 463, "Hotkeys")
        for t in ["F1   Start the macro (or the button)", "F3   Stop the macro", "F4   Start appraising (or the button)"
            , "Everything else is found on screen.", "Keep this window off the game."]
            Txt(256, 190 + (A_Index - 1) * 48, t, 20)
        Box(252, 525, 220, 44, 0x292540, 10)
        Txt(362, 547, "Copy error log", 21, 0xF1EEFC, 1)
        Hit(252, 525, 220, 44, CopyLog)
    }

    if (page != "Appraise") {
        Box(787, 121, 280, 460, 0x171426)
        for bh in [14, 22, 30]
            Box(808 + (A_Index - 1) * 11, 162 - bh, 7, bh, 0x7442F5, 2)
        Txt(853, 147, "Status", 28, , , 1)
        Stroke([788, 172, 1066, 172], 0x302B4A, 1.5)
        s := Floor(st.secs)
        info := [["Status:", st.state], ["Time:", Format("{:02}:{:02}:{:02}", s // 3600, Mod(s // 60, 60), Mod(s, 60))]
            , ["Reels Done:", st.reels], ["Shakes:", st.shakes]]
        for row in info {
            Txt(808, 206 + (A_Index - 1) * 41, row[1])
            Txt(1049, 206 + (A_Index - 1) * 41, row[2], 21, A_Index = 1 ? 0x9A74FF : 0xF1EEFC, 2)
        }
        Stroke([808, 367, 1046, 367], 0x302B4A, 3)
        Txt(808, 401, "Tip", 25, 0x9A74FF, , 1)
        Txt(808, 432, "Make sure you’re in Fisch and have a fishing rod equipped!", 21, 0xA9A4C0, 0, 0, 245)
    }
    Stroke([215, 603, 1080, 603], 0x302B4A, 1)
    Dot(248, 621, 9, 0x7442F5)
    Txt(273, 621, st.msg, 18, 0xA9A4C0)
    Txt(1064, 621, "TideX v" VERSION, 18, 0xA9A4C0, 2)

    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "ptr", bm, "ptr*", &hbm := 0, "uint", 0xFF100E1A)
    pic.Value := "HBITMAP:*" hbm
    DllCall("DeleteObject", "ptr", hbm)
    DllCall("gdiplus\GdipDeleteGraphics", "ptr", g)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bm)
}

; ========== OCR library by Descolada (github.com/Descolada/OCR), used by Appraise ==========

/**
 * OCR library: a wrapper for the the UWP Windows.Media.Ocr library.
 * Based on the UWP OCR function for AHK v1 by malcev.
 * 
 * Ways of initiating OCR:
 * OCR(RandomAccessStreamOrSoftwareBitmap, Options?)
 * OCR.FromDesktop(Options?)
 * OCR.FromMonitor(Monitor?, Options?)
 * OCR.FromRect(X, Y, W, H, Options?)
 * OCR.FromWindow(WinTitle:="", Options?, WinText:="", ExcludeTitle:="", ExcludeText:="")
 *      Note: the result object coordinates will be in CoordMode "Pixel"
 * OCR.FromFile(FileName, Options?)
 * OCR.FromBitmap(bitmap, Options?, hDC?)
 * OCR.FromPDF(FileName, Options?, Start:=1, End?, Password:="") => returns an array of results for each PDF page
 * OCR.FromPDFPage(FileName, page, Options?)
 *   Helper functions for PDF OCR:
 *      OCR.GetPdfPageCount(FileName, Password:="")
 *      OCR.GetPdfPageProperties(FileName, Page, Password:="")
 * 
 * Options can be an object containing none or all of these elements:
 * {
 *      lang: OCR language. Default is first from available languages. This can also be a function which evaluates to a language string.
 *      scale: a Float scale factor to zoom the image in or out, which might improve detection. 
 *             The resulting coordinates will be adjusted to scale. Default is 1.
 *      grayscale: Boolean 0 | 1 whether to convert the image to black-and-white. Default is 0.
 *      monochrome: 0-255, converts all pixels with luminosity less than the threshold to black, otherwise to white. Default is 0 (no conversion).
 *      invertcolors: Boolean 0 | 1, whether to invert the colors of the image. Default is 0.
 *      rotate: 0 | 90 | 180 | 270, can be used to rotate the image clock-wise by degrees. Default is 0.
 *      flip: 0 | "x" | "y", can be used to flip the image on the x- or y-axis. Default is 0.
 *      x, y, w, h: can be used to crop the image. This is applied before scaling. Default is no cropping.
 *      decoder: gif | ico | jpeg | jpegxr | png | tiff | bmp. Optional bitmap codec name to decode RandomAccessStream. Default is automatic detection. 
 * }
 * 
 * Note: Options also accepts any optional parameters after it like named parameters.
 * Eg. OCR.FromMonitor({lang:"en-us", monitor:2})
 * 
 * Additional methods:
 * OCR.GetAvailableLanguages()
 * OCR.LoadLanguage(lang:="FirstFromAvailableLanguages")
 * OCR.WaitText(needle, timeout:=-1, func?, casesense:=False, comparefunc?)
 *      Calls a func (the provided OCR method) until a string is found
 * OCR.WordsBoundingRect(words*)
 *      Returns the bounding rectangle for multiple words
 * OCR.ClearAllHighlights()
 *      Removes all highlights created by Result.Highlight
 * OCR.Cluster(objs, eps_x:=-1, eps_y:=-1, minPts:=1, compareFunc?, &noise?)
 *      Clusters objects (by default based on distance from eachother). Can be used to create more
 *      accurate "Line" results.
 * OCR.SortArray(arr, optionsOrCallback:="N", key?)
 *      Sorts an array in-place, optionally by object keys or using a callback function.
 * OCR.ReverseArray(arr)
 *      Reverses an array in-place.
 * OCR.UniqueArray(arr)
 *      Returns an array with unique values.
 * OCR.FlattenArray(arr)
 *      Returns a one-dimensional array from a multi-dimensional array
 * 
 * Properties:
 * OCR.MaxImageDimension
 * MinImageDimension is not documented, but appears to be 40 pixels (source: user FanaticGuru in AutoHotkey forums)
 * OCR.PerformanceMode
 *      Increases speed of OCR acquisition by about 20-50ms if set to 1, but also increases CPU usage. Default is 0.
 * OCR.DisplayImage
 *      If set to True then the captured image is displayed on the screen before proceeding to OCR-ing the image.
 * 
 * OCR returns an OCR.Result object:
 * Result.Text         => All recognized text
 * Result.TextAngle    => Clockwise rotation of the recognized text 
 * Result.Lines        => Array of all OCR.Line objects
 * Result.Words        => Array of all OCR.Word objects
 * Result.ImageWidth   => Used image width
 * Result.ImageHeight  => Used image height
 * 
 * Result.FindString(Needle, Options?)
 *      Finds a string in the result. Possible options (see descriptions at the function definition): 
 *      {CaseSense: False, IgnoreLinebreaks: False, AllowOverlap: false, i: 1, x, y, w, h, SearchFunc}
 * Result.FindStrings(Needle, Options?)
 *      Finds all strings in the result. 
 * Result.Filter(callback)
 *      Returns a filtered result object that contains only words that satisfy the callback function
 * Result.Crop(x1, y1, x2, y2)
 *      Crops the result object to contain only results from an area defined by points (x1,y1) and (x2,y2). 
 * 
 * OCR.Line object:
 * Line.Text         => Recognized text of the line
 * Line.Words        => Array of Word objects for the Line
 * Line.x,y,w,h      => Size and location of the Line. 
 * 
 * OCR.Word object:
 * Word.Text         => Recognized text of the word
 * Word.x,y,w,h      => Size and location of the Word. 
 * Word.BoundingRect => Bounding rectangle of the Word in format {x,y,w,h}. 
 * 
 * OCR.Result, OCR.Line, and OCR.Word also all have some common methods:
 * 
 * Result.Click(WhichButton?, ClickCount?, DownOrUp?)
 *      Clicks an object (Word, FindString result etc)
 * Result.ControlClick(WinTitle?, WinText?, WhichButton?, ClickCount?, Options?, ExcludeTitle?, ExcludeText?)
 *      ControlClicks an object (Word, FindString result etc)
 * Result.Highlight(showTime?, color:="Red", d:=2)
 *      Highlights a Word, Line, or object with {x,y,w,h} properties on the screen (default: 2 seconds), or removes the highlighting
 * 
 * Additional notes:
 * Languages are recognized in BCP-47 language tags. Eg. OCR.FromFile("myfile.bmp", {lang: "en-AU"})
 * Languages can be installed for example with PowerShell (run as admin): Install-Language <language-tag>
 *      or from Language settings in Settings.
 * Not all language packs support OCR though. A list of supported language can be gotten from 
 * Powershell (run as admin) with the following command: Get-WindowsCapability -Online | Where-Object { $_.Name -Like 'Language.OCR*' } 
 */
class OCR {
    static Version => "2.0.0"
    static IID_IRandomAccessStream := "{905A0FE1-BC53-11DF-8C49-001E4FC686DA}"
         , IID_IPicture            := "{7BF80980-BF32-101A-8BBB-00AA00300CAB}"
         , IID_IAsyncInfo          := "{00000036-0000-0000-C000-000000000046}"
         , IID_IAsyncOperation_OcrResult        := "{c7d7118e-ae36-59c0-ac76-7badee711c8b}"
         , IID_IAsyncOperation_SoftwareBitmap   := "{c4a10980-714b-5501-8da2-dbdacce70f73}"
         , IID_IAsyncOperation_BitmapDecoder    := "{aa94d8e9-caef-53f6-823d-91b6e8340510}"
         , IID_IAsyncOperationCompletedHandler_OcrResult        := "{989c1371-444a-5e7e-b197-9eaaf9d2829a}"
         , IID_IAsyncOperationCompletedHandler_SoftwareBitmap   := "{b699b653-33ed-5e2d-a75f-02bf90e32619}"
         , IID_IAsyncOperationCompletedHandler_BitmapDecoder    := "{bb6514f2-3cfb-566f-82bc-60aabd302d53}"
         , IID_IPdfDocumentStatics := "{433A0B5F-C007-4788-90F2-08143D922599}"
         , Vtbl_GetDecoder := {bmp:6, jpg:7, jpeg:7, png:8, tiff:9, gif:10, jpegxr:11, ico:12}
         , PerformanceMode := 0
         , DisplayImage := 0

    class IBase {
        __OCR := OCR
        __New(ptr?) {
            if IsSet(ptr) {
                if !ptr
                    throw ValueError('Invalid IUnknown interface pointer', -2, this.__Class)
                else if IsObject(ptr) {
                    if ptr.HasProp("Relative")
                        this.DefineProp("Relative", {value: ptr.Relative})
                    ptr := 0
                }
            }
            this.DefineProp("ptr", {Value:ptr ?? 0})
        }
        __Delete() => this.ptr ? ObjRelease(this.ptr) : 0
    }

    static __New() {
        this.LanguageFactory := this.CreateClass("Windows.Globalization.Language", ILanguageFactory := "{9B0252AC-0C27-44F8-B792-9793FB66C63E}")
        this.SoftwareBitmapFactory := this.CreateClass("Windows.Graphics.Imaging.SoftwareBitmap", "{c99feb69-2d62-4d47-a6b3-4fdb6a07fdf8}")
        this.BitmapTransform := this.CreateClass("Windows.Graphics.Imaging.BitmapTransform")
        this.BitmapDecoderStatics := this.CreateClass("Windows.Graphics.Imaging.BitmapDecoder", IBitmapDecoderStatics := "{438CCB26-BCEF-4E95-BAD6-23A822E58D01}")
        this.BitmapEncoderStatics := this.CreateClass("Windows.Graphics.Imaging.BitmapEncoder", IBitmapDecoderStatics := "{a74356a7-a4e4-4eb9-8e40-564de7e1ccb2}")
        this.SoftwareBitmapStatics := this.CreateClass("Windows.Graphics.Imaging.SoftwareBitmap", ISoftwareBitmapStatics := "{df0385db-672f-4a9d-806e-c2442f343e86}")
        this.OcrEngineStatics := this.CreateClass("Windows.Media.Ocr.OcrEngine", IOcrEngineStatics := "{5BFFA85A-3384-3540-9940-699120D428A8}")
        ComCall(6, this.OcrEngineStatics, "uint*", &MaxImageDimension:=0)   ; MaxImageDimension
        this.MaxImageDimension := MaxImageDimension
        DllCall("Dwmapi\DwmIsCompositionEnabled", "Int*", &compositionEnabled:=0)
        this.CAPTUREBLT := compositionEnabled ? 0 : 0x40000000
        /*  // Based on code by AHK forums user Xtra
            unsigned int Convert_GrayScale(unsigned int bitmap[], unsigned int w, unsigned int h, unsigned int Stride)
            {
                unsigned int a, r, g, b, gray, ARGB;
                unsigned int x, y, offset = Stride/4;
                for (y = 0; y < h * offset; y += offset) {
                    for (x = 0; x < w; ++x) {
                        ARGB = bitmap[x+y];
                        a = ARGB & 0xFF000000;
                        r = (ARGB & 0x00FF0000) >> 16;
                        g = (ARGB & 0x0000FF00) >> 8;
                        b = (ARGB & 0x000000FF);
                        gray = ((300 * r) + (590 * g) + (110 * b)) >> 10;
                        bitmap[x+y] = (gray << 16) | (gray << 8) | gray | a;
                    }
                }
                return 0;
            }
         */
        this.GrayScaleMCode := this.MCode((A_PtrSize = 4) 
        ? "2,x86:VVdWU4PsCIt8JCiLdCQki0QkIMHvAg+v94k0JIX2dH+FwHR7jTS9AAAAAIl0JASLdCQcjRyGMfaNtCYAAAAAkItEJByNDLCNtCYAAAAAZpCLEYPBBInQD7buwegQae1OAgAAD7bAacAsAQAAAegPtuqB4gAAAP9r7W4B6MHoConFCcLB4AjB5RAJ6gnQiUH8Odl1vAH+A1wkBDs0JHKhg8QIMcBbXl9dww==" 
        : "2,x64:V1ZTQcHpAkSJxkiJy0GJ00EPr/GF9nRnRTHAhdJ0YJBEicEPH0QAAInIg8EBTI0Ug0GLEonQD7b+wegQaf9OAgAAD7bAacAsAQAAAfgPtvqB4gAAAP9r/24B+MHoConHCcLB4AjB5xAJ+gnCQYkSRDnZdbRFAchFActBOfByoTHAW15fww==")
        /*
            unsigned int Invert_Colors(unsigned int bitmap[], unsigned int w, unsigned int h, unsigned int Stride)
            {
                unsigned int a, r, g, b, gray, ARGB;
                unsigned int x, y, offset = Stride/4;
                for (y = 0; y < h * offset; y += offset) {
                    for (x = 0; x < w; ++x) {
                        ARGB = bitmap[x+y];
                        a = ARGB & 0xFF000000;
                        r = (ARGB & 0x00FF0000) >> 16;
                        g = (ARGB & 0x0000FF00) >> 8;
                        b = (ARGB & 0x000000FF);
                        bitmap[x+y] = ((255-r) << 16) | ((255-g) << 8) | (255-b) | a;
                    }
                }
                return 0;
            }
        */
        this.InvertColorsMCode := this.MCode((A_PtrSize = 4)
        ? "2,x86:VVdWU4PsCItsJCiLfCQki0QkIMHtAg+v/Yk8JIX/dGeFwHRjjTytAAAAAIl8JASLfCQcjTSHMf+NtCYAAAAAkItEJByNDLiNtCYAAAAAZpCLEYPBBInQidOB4v8AAP/30PfTgPL/JQAA/wCB4wD/AAAJ2AnQiUH8OfF11AHvA3QkBDs8JHK5g8QIMcBbXl9dww=="
        : "2,x64:V1ZTQcHpAkSJx0iJzonTQQ+v+YX/dFNFMcCF0nRMZpBEicEPH0QAAInIg8EBTI0chkGLE4nQQYnSgeL/AAD/99BB99KA8v8lAAD/AEGB4gD/AABECdAJ0EGJAznLdclFAchEActBOfhytjHAW15fww==")
        /*
            unsigned int Convert_Monochrome(unsigned int bitmap[], unsigned int w, unsigned int h, unsigned int Stride, unsigned int threshold)
            {
                unsigned int a, r, g, b, ARGB;
                unsigned int x, y, offset = Stride / 4;
                for (y = 0; y < h * offset; y += offset) {
                    for (x = 0; x < w; ++x) {
                        ARGB = bitmap[x + y];
                        a = ARGB & 0xFF000000;
                        r = (ARGB & 0x00FF0000) >> 16;
                        g = (ARGB & 0x0000FF00) >> 8;
                        b = (ARGB & 0x000000FF);
                        unsigned int luminance = (77 * r + 150 * g + 29 * b) >> 8;
                        bitmap[x + y] = (luminance > threshold) ? 0xFFFFFFFF : 0xFF000000;
                    }
                }
                return 0;
            }
        */
        this.MonochromeMCode := this.MCode((A_PtrSize = 4)
        ? "2,x86:VVdWU4PsDIt0JCyLTCQoi0QkJIt8JDDB7gIPr86JNCSJTCQEhcl0aYXAdGXB5gIx7Yl0JAiLdCQgjTSGjXQmAItEJCCNDKiNtCYAAAAAZpCLEYnTD7bGD7bSwesQacCWAAAAD7bba9Ida9tNAdgB0MHoCDn4dinHAf////+DwQQ58XXMAywkA3QkCDlsJAR3r4PEDDHAW15fXcONdCYAkMcBAAAA/4PBBDnxdaMDLCQDdCQIOWwkBHeG69U="
        : "2,x64:VVdWU4t0JEhBwekCRInHSInLQYnTQQ+v+YX/dFyF0nRYRTHADx9AAESJwQ8fRAAAichMjRSDQYsSidUPtsYPttLB7RBpwJYAAABAD7bta9Ida+1NAegB0MHoCDnwdiGDwQFBxwL/////QTnLdcJFAchFActEOcd3rzHAW15fXcODwQFBxwIAAAD/RDnZdaFFAchFActEOcd3juvd")
    }

    /**
     * Returns an OCR results object for an IRandomAccessStream.
     * Images of other types should be first converted to this format (eg from file, from bitmap).
     * @param RandomAccessStreamOrSoftwareBitmap Pointer or an object containing a ptr to a RandomAccessStream or SoftwareBitmap
     * @param {String} lang OCR language. Default is first from available languages.
     * @param {Integer|Object} transform Either a scale factor number, or an object {scale:Float, grayscale:Boolean, invertcolors:Boolean, monochrome:0-255, rotate: 0 | 90 | 180 | 270, flip: 0 | "x" | "y"}
     * @param {String} decoder Optional bitmap codec name to decode RandomAccessStream. Default is automatic detection.
     *  Possible values are gif, ico, jpeg, jpegxr, png, tiff, bmp.
     * @returns {OCR.Result} 
     */
    static Call(RandomAccessStreamOrSoftwareBitmap, Options:=0) {
        local SoftwareBitmap := 0, RandomAccessStream := 0, lang:="FirstFromAvailableLanguages", width, height, x := 0, y := 0, w := 0, h := 0, scale, grayscale, invertcolors, monochrome, OcrResult := this.Result(), Result, transform := 0, decoder := 0
        this.__ExtractTransformParameters(Options, &transform)
        scale := transform.scale, grayscale := transform.grayscale, invertcolors := transform.invertcolors, monochrome := transform.monochrome, rotate := transform.rotate, flip := transform.flip
        this.__ExtractNamedParameters(Options, "x", &x, "y", &y, "w", &w, "h", &h, "language", &lang, "lang", &lang, "decoder", &decoder)
        this.LoadLanguage(lang)
        local customRegion := x || y || w || h

        try SoftwareBitmap := ComObjQuery(RandomAccessStreamOrSoftwareBitmap, "{689e0708-7eef-483f-963f-da938818e073}") ; ISoftwareBitmap
        if SoftwareBitmap {
            ComCall(8, SoftwareBitmap, "uint*", &width:=0)   ; get_PixelWidth
            ComCall(9, SoftwareBitmap, "uint*", &height:=0)   ; get_PixelHeight
            this.ImageWidth := width, this.ImageHeight := height
            if (Floor(width*scale) > this.MaxImageDimension) or (Floor(height*scale) > this.MaxImageDimension)
               throw ValueError("Image is too big - " width "x" height ".`nIt should be maximum - " this.MaxImageDimension " pixels (with scale applied)")
            if scale != 1 || customRegion || rotate || flip
                SoftwareBitmap := this.TransformSoftwareBitmap(SoftwareBitmap, &width, &height, scale, rotate, flip, x?, y?, w?, h?)
            goto SoftwareBitmapCommon
        }
        RandomAccessStream := RandomAccessStreamOrSoftwareBitmap

        if decoder {
            ComCall(this.Vtbl_GetDecoder.%decoder%, this.BitmapDecoderStatics, "ptr", DecoderGUID:=Buffer(16))
            ComCall(15, this.BitmapDecoderStatics, "ptr", DecoderGUID, "ptr", RandomAccessStream, "ptr*", BitmapDecoder:=ComValue(13,0))   ; CreateAsync
        } else
            ComCall(14, this.BitmapDecoderStatics, "ptr", RandomAccessStream, "ptr*", BitmapDecoder:=ComValue(13,0))   ; CreateAsync
            this.WaitForAsync(&BitmapDecoder)

        BitmapFrame := ComObjQuery(BitmapDecoder, IBitmapFrame := "{72A49A1C-8081-438D-91BC-94ECFC8185C6}")
        ComCall(12, BitmapFrame, "uint*", &width:=0)   ; get_PixelWidth
        ComCall(13, BitmapFrame, "uint*", &height:=0)   ; get_PixelHeight
        if (width > this.MaxImageDimension) or (height > this.MaxImageDimension)
           throw ValueError("Image is too big - " width "x" height ".`nIt should be maximum - " this.MaxImageDimension " pixels")

        BitmapFrameWithSoftwareBitmap := ComObjQuery(BitmapDecoder, IBitmapFrameWithSoftwareBitmap := "{FE287C9A-420C-4963-87AD-691436E08383}")
        OcrResult.ImageWidth := width, OcrResult.ImageHeight := height
        if !(customRegion || rotate || flip) && (width < 40 || height < 40 || scale != 1) {
            scale := scale = 1 ? 40.0 / Min(width, height) : scale
            ComCall(7, this.BitmapTransform, "int", width := Floor(width*scale)) ; put_ScaledWidth
            ComCall(9, this.BitmapTransform, "int", height := Floor(height*scale)) ; put_ScaledHeight
            ComCall(8, BitmapFrame, "uint*", &BitmapPixelFormat:=0) ; get_BitmapPixelFormat
            ComCall(9, BitmapFrame, "uint*", &BitmapAlphaMode:=0) ; get_BitmapAlphaMode
            ComCall(8, BitmapFrameWithSoftwareBitmap, "uint", BitmapPixelFormat, "uint", BitmapAlphaMode, "ptr", this.BitmapTransform, "uint", IgnoreExifOrientation := 0, "uint", DoNotColorManage := 0, "ptr*", SoftwareBitmap:=this.IBase()) ; GetSoftwareBitmapAsync
        } else {
            ComCall(6, BitmapFrameWithSoftwareBitmap, "ptr*", SoftwareBitmap:=this.IBase())   ; GetSoftwareBitmapAsync
        }
        this.WaitForAsync(&SoftwareBitmap)
        if customRegion || rotate || flip || scale != 1
            SoftwareBitmap := this.TransformSoftwareBitmap(SoftwareBitmap, &width, &height, scale, rotate, flip, x?, y?, w?, h?)

        SoftwareBitmapCommon:

        if (grayscale || invertcolors || monochrome || this.DisplayImage) {
            ComCall(15, SoftwareBitmap, "int", 2, "ptr*", &BitmapBuffer := 0) ; LockBuffer
            MemoryBuffer := ComObjQuery(BitmapBuffer, "{fbc4dd2a-245b-11e4-af98-689423260cf8}")
            ComCall(6, MemoryBuffer, "ptr*", &MemoryBufferReference := 0) ; CreateReference
            BufferByteAccess := ComObjQuery(MemoryBufferReference, "{5b0d3235-4dba-4d44-865e-8f1d0e4fd04d}")
            ComCall(3, BufferByteAccess, "ptr*", &SoftwareBitmapByteBuffer:=0, "uint*", &BufferSize:=0) ; GetBuffer
           
            if grayscale
                DllCall(this.GrayScaleMCode, "ptr", SoftwareBitmapByteBuffer, "uint", width, "uint", height, "uint", (width*4+3) // 4 * 4, "cdecl uint")

            if monochrome
                DllCall(this.MonochromeMCode, "ptr", SoftwareBitmapByteBuffer, "uint", width, "uint", height, "uint", (width*4+3) // 4 * 4, "uint", monochrome, "cdecl uint")
            
            if invertcolors
                DllCall(this.InvertColorsMCode, "ptr", SoftwareBitmapByteBuffer, "uint", width, "uint", height, "uint", (width*4+3) // 4 * 4, "cdecl uint")
    
            if this.DisplayImage {
                local hdc := DllCall("GetDC", "ptr", 0, "ptr"), bi := Buffer(40, 0), hbm
                NumPut("uint", 40, "int", width, "int", -height, "ushort", 1, "ushort", 32, bi)
                hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &ppvBits:=0, "ptr", 0, "uint", 0, "ptr")
                DllCall("ntdll\memcpy", "ptr", ppvBits, "ptr", SoftwareBitmapByteBuffer, "uint", BufferSize, "cdecl")
                DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc, "Int")
                this.DisplayHBitmap(hbm)
            }
            
            BufferByteAccess := "", ObjRelease(MemoryBufferReference), MemoryBuffer := "", ObjRelease(BitmapBuffer) ; Release in correct order
        }

        ComCall(6, this.OcrEngine, "ptr", SoftwareBitmap, "ptr*", Result:=ComValue(13,0))   ; RecognizeAsync
        this.WaitForAsync(&Result)
        OcrResult.Ptr := Result.Ptr, ObjAddRef(OcrResult.ptr)

        ; Cleanup
        if RandomAccessStream is this.IBase
            this.CloseIClosable(RandomAccessStream)
        if SoftwareBitmap is this.IBase
            this.CloseIClosable(SoftwareBitmap)

        if scale != 1 || x != 0 || y != 0
            this.NormalizeCoordinates(OcrResult, scale, x, y)

        return OcrResult
    }

    static ClearAllHighlights() => this.Result.Prototype.Highlight("clearall")

    class Result extends OCR.Common {
        ; Gets the recognized text.
        Text {
            get {
                ComCall(8, this, "ptr*", &hAllText:=0)   ; get_Text
                buf := DllCall("Combase.dll\WindowsGetStringRawBuffer", "ptr", hAllText, "uint*", &length:=0, "ptr")
                this.DefineProp("Text", {Value:StrGet(buf, "UTF-16")})
                this.__OCR.DeleteHString(hAllText)
                return this.Text
            }
        }

        ; Gets the clockwise rotation of the recognized text, in degrees, around the center of the image.
        TextAngle {
            get => (ComCall(7, this, "double*", &value:=0), value)
        }

        ; Returns all Line objects for the result.
        Lines {
            get {
                ComCall(6, this, "ptr*", LinesList:=ComValue(13, 0)) ; get_Lines
                ComCall(7, LinesList, "int*", &count:=0) ; count
                lines := []
                loop count {
                    ComCall(6, LinesList, "int", A_Index-1, "ptr*", Line:=this.__OCR.Line(this)) 
                    lines.Push(Line)
                }
                this.DefineProp("Lines", {Value:lines})
                return lines
            }
        }

        ; Returns all Word objects for the result. Equivalent to looping over all the Lines and getting the Words.
        Words {
            get {
                local words := [], line, word
                for line in this.Lines
                    for word in line.Words
                        words.Push(word)
                this.DefineProp("Words", {Value:words})
                return words
            }
        }

        BoundingRect {
            get => this.DefineProp("BoundingRect", {Value:this.__OCR.WordsBoundingRect(this.Words*)}).BoundingRect
        }

        /**
         * Finds a string in the search results, and returns a new Result object.
         * If the match is partial then the result will contain the whole word: in "hello world" searching "wo" will return "world".
         * To force a full word search instead of a partial search, use IgnoreLinebreaks:True 
         *  and add a space to the beginning and end: " hello "
         * To search multi-line matches, set IgnoreLinebreaks:True and use a linebreak in the needle: "hello`nworld"
         * @param Needle The string to find. 
         * @param Options Extra search options object, which can contain the following properties:
         *  CaseSense: False (this is ignored if a custom SearchFunc is used)
         *  IgnoreLinebreaks: False (if this is True, then linebreaks are converted to whitespaces, otherwise remain `n)
         *  AllowOverlap: False (if True then the needle can overlap itself)
         *  i: 1 (which occurrence of the needle to find)
         *  x, y, w, h: defines the search area inside the result object
         *  SearchFunc: default is InStr, but if a custom function is provided then it needs to return
         *      the needle location in the haystack, and accept arguments (Haystack, Needle, &FoundMatch)
         *      This can used for example to perform a RegEx search by providing RegExMatch
         * @returns {Object} 
         */
        FindString(Needle, Options := "") => this.__FindString(Needle, Options, 0)

        /**
         * Finds all strings matching the needle in the search results. Returns an array of Result objects.
         * @param Needle The string to find. 
         * @param Options See Result.FindString. {CaseSense: False, IgnoreLinebreaks: False, AllowOverlap: false, i: 1, x, y, w, h, SearchFunc}
         *  If i is specified then the result object will contains matches starting from i.
         * @returns {Array} 
         */
        FindStrings(Needle, Options := "") => this.__FindString(Needle, Options, true)

        __FindString(Needle, Options, All) {
            local CaseSense := false, IgnoreLinebreaks := false, AllowOverlap := false, i := 1, SearchFunc, x, y, w, h
            local currentHaystack, fullHaystackLinebreaks := "`n", offset := 0, line, counter := 0, x1, y1, x2, y2, result, results := [], word

            if !(Needle is String)
                throw TypeError("Needle is required to be a string, not type " Type(Needle), -1)
            if Trim(Needle, " `t`n`r") == ""
                throw ValueError("Needle cannot be an empty string", -1)

            this.__OCR.__ExtractNamedParameters(Options, "CaseSense", &CaseSense, "IgnoreLinebreaks", &IgnoreLinebreaks, "AllowOverlap", &AllowOverlap, "i", &i, "SearchFunc", &SearchFunc, "x", &x, "y", &y, "w", &w, "h", &h)

            if !IsSet(SearchFunc)
                SearchFunc := (haystack, needle, &foundstr) => (pos := InStr(haystack, needle, casesense), foundstr := SubStr(haystack, pos, StrLen(needle)), pos)

            if (IsSet(x) || IsSet(y) || IsSet(w) || IsSet(h)) {
                x1 := x ?? -100000, y1 := y ?? -100000, x2 := IsSet(w) ? x + w : 100000, y2 := IsSet(h) ? y + h : 100000 
            }

            tokenizedHaystack := [IgnoreLinebreaks ? " " : "`n"]
            for Line in this.Lines {
                fullHaystackLinebreaks .= line.Text "`n"
                for Word in Line.Words
                    tokenizedHaystack.Push(Word, " ")
                tokenizedHaystack.Pop()
                tokenizedHaystack.Push(IgnoreLinebreaks ? " " : "`n")
            }

            fullHaystackNoLinebreaks := StrReplace(fullHaystackLinebreaks, "`n", " ") ; Make sure the words are in the same order as the tokenized version
            fullHaystack := IgnoreLinebreaks ? fullHaystackNoLinebreaks : fullHaystackLinebreaks

            Needle := RegExReplace(StrReplace(Needle, "`t", " "), " +", " ")

            fullFirst := SubStr(Needle, 1, 1) ~= "[ \n]", fullLast := SubStr(Needle, -1, 1) ~= "[ \n]"

            currentHaystack := fullHaystack
            Loop {
                if !(loc := SearchFunc(currentHaystack, Needle, &foundNeedle))
                    break

                if IsObject(foundNeedle)
                    foundNeedle := foundNeedle[]

                foundLen := AllowOverlap ? 1 : StrLen(foundNeedle)
                currentHaystack := SubStr(currentHaystack, loc + foundLen) ; Remove the match from the haystack, allowing overlap
                offset += loc + foundLen - 1

                if ++counter < i
                    continue

                tokenizedNeedle := []
                ; Tokenize the needle
                for wsNeedle in wsSplit := StrSplit(foundNeedle, " ") {
                    for lbNeedle in lbSplit := StrSplit(wsNeedle, "`n") {
                        tokenizedNeedle.Push(lbNeedle, "`n")
                    }
                    if lbSplit.Length
                        tokenizedNeedle.Pop()
                    tokenizedNeedle.Push(" ")
                }
                tokenizedNeedle.Pop()
                
                preceding := SubStr(fullHaystackNoLinebreaks, 1, offset - foundLen)
                ; Find first Word location
                StrReplace(preceding, " ",,, &startingWord:=0)
                startingWord := startingWord*2 + fullFirst - 1 ; Substracted 1 to allow subsequent loop to just add A_Index

                foundNeedle := "", foundWords := [], foundLines := [], line := this.__OCR.Line(this), line.DefineProp("Words", {value:[]}), line.DefineProp("Text", {value:""})
                Loop tokenizedNeedle.Length {
                    word := tokenizedHaystack[startingWord + A_Index]
                    if (word == "`n") {
                        foundNeedle .= line.Text
                        line.Text := RTrim(line.Text), foundLines.Push(line)
                        line := this.__OCR.Line(this), line.DefineProp("Words", {value:[]}), line.DefineProp("Text", {value:""})
                    }
                    if !IsObject(word)
                        continue
                    If IsSet(x1) && (word.x < x1 || word.y < y1 || word.x+word.w > x2 || word.y+word.h > y2) {
                        counter--
                        continue 2
                    }
                    line.Words.Push(word), line.Text .= word.Text " "
                    foundWords.Push(word)
                }
                if line.Text {
                    foundNeedle .= line.Text
                    line.Text := RTrim(line.Text), foundLines.Push(line)
                }

                result := this.Clone(), ObjAddRef(this.ptr)
                result.DefineProp("BoundingRect", {value: this.__OCR.WordsBoundingRect(foundWords*)})
                result.DefineProp("Lines", {value: foundLines})
                result.DefineProp("Words", {value: foundWords})
                result.DefineProp("Text", {value: foundNeedle})
                if All {
                    results.Push(result)
                } else
                    return result
            }
            if All
                return results

            throw TargetError('The target string "' Needle '" was not found', -1)
        }
    
        /**
         * Filters out all the words that do not satisfy the callback function and returns a new OCR.Result object
         * @param {Object} callback The callback function that accepts a OCR.Word object.
         * If the callback returns 0 then the word is filtered out (rejected), otherwise is kept.
         * @returns {OCR.Result}
         */
        Filter(callback) {
            if !HasMethod(callback)
                throw ValueError("Filter callback must be a function", -1)
            local result := this.Clone(), line, croppedLines := [], croppedText := "", croppedWords := [], lineText := "", word
            ObjAddRef(result.ptr)
            for line in result.Lines {
                croppedWords := [], lineText := ""
                for word in line.Words {
                    if callback(word)
                        croppedWords.Push(word), lineText .= word.Text " "
                }
                if croppedWords.Length {
                    line := this.__OCR.Line()
                    line.DefineProp("Text", {value:Trim(lineText)})
                    line.DefineProp("Words", {value:croppedWords})
                    croppedLines.Push(line)
                    croppedText .= lineText
                }
            }
            result.DefineProp("Lines", {Value:croppedLines})
            result.DefineProp("Text", {Value:Trim(croppedText)})
            result.DefineProp("Words", this.__OCR.Result.Prototype.GetOwnPropDesc("Words"))
            return result
        }
    
        /**
         * Crops the result object to contain only results from an area defined by points (x1,y1) and (x2,y2).
         * Note that these coordinates are relative to the result object, not to the screen.
         * @param {Integer} x1 x coordinate of the top left corner of the search area
         * @param {Integer} y1 y coordinate of the top left corner of the search area
         * @param {Integer} x2 x coordinate of the bottom right corner of the search area
         * @param {Integer} y2 y coordinate of the bottom right corner of the search area
         * @returns {OCR.Result}
         */
        Crop(x1:=-100000, y1:=-100000, x2:=100000, y2:=100000) => this.Filter((word) => word.x >= x1 && word.y >= y1 && (word.x+word.w) <= x2 && (word.y+word.h) <= y2)
    }
    class Line extends OCR.Common {
        ; Gets the recognized text for the line.
        Text {
            get {
                ComCall(7, this, "ptr*", &hText:=0)   ; get_Text
                buf := DllCall("Combase.dll\WindowsGetStringRawBuffer", "ptr", hText, "uint*", &length:=0, "ptr")
                text := StrGet(buf, "UTF-16")
                this.__OCR.DeleteHString(hText)
                this.DefineProp("Text", {Value:text})
                return text
            }
        }

        ; Gets the Word objects for the line
        Words {
            get {
                ComCall(6, this, "ptr*", WordsList:=ComValue(13, 0))   ; get_Words
                ComCall(7, WordsList, "int*", &WordsCount:=0)   ; Words count
                words := []
                loop WordsCount {
                   ComCall(6, WordsList, "int", A_Index-1, "ptr*", Word:=this.__OCR.Word(this))
                   words.Push(Word)
                }
                this.DefineProp("Words", {Value:words})
                return words
            }
        }

        BoundingRect {
            get => this.DefineProp("BoundingRect", {Value:this.__OCR.WordsBoundingRect(this.Words*)}).BoundingRect
        }
    }

    class Word extends OCR.Common {
        ; Gets the recognized text for the word
        Text {
            get {
                ComCall(7, this, "ptr*", &hText:=0)   ; get_Text
                buf := DllCall("Combase.dll\WindowsGetStringRawBuffer", "ptr", hText, "uint*", &length:=0, "ptr")
                text := StrGet(buf, "UTF-16")
                this.__OCR.DeleteHString(hText)
                this.DefineProp("Text", {Value:text})
                return text
            }
        }

        /**
         * Gets the bounding rectangle of the text in {x,y,w,h} format. 
         * The bounding rectangles coordinate system will be dependant on the image capture method.
         * For example, if the image was captured as a rectangle from the screen, then the coordinates
         * will be relative to the left top corner of the screen.
         */
        BoundingRect {
            get {
                ComCall(6, this, "ptr", RECT := Buffer(16, 0))   ; get_BoundingRect
                this.DefineProp("x", {Value:Integer(NumGet(RECT, 0, "float"))})
                , this.DefineProp("y", {Value:Integer(NumGet(RECT, 4, "float"))})
                , this.DefineProp("w", {Value:Integer(NumGet(RECT, 8, "float"))})
                , this.DefineProp("h", {Value:Integer(NumGet(RECT, 12, "float"))})
                return this.DefineProp("BoundingRect", {Value:{x:this.x, y:this.y, w:this.w, h:this.h}}).BoundingRect
            }
        }
    }

    class Common extends OCR.IBase {
        x {
            get => this.BoundingRect.x
        } 
        y {
            get => this.BoundingRect.y
        }
        w {
            get => this.BoundingRect.w
        }
        h {
            get => this.BoundingRect.h
        }
    
        /**
         * Highlights the object on the screen with a red box
         * @param {number} showTime Default is 2 seconds.
         * * Unset - if highlighting exists then removes the highlighting, otherwise pauses for 2 seconds
         * * 0 - Indefinite highlighting
         * * Positive integer (eg 2000) - will highlight and pause for the specified amount of time in ms
         * * Negative integer - will highlight for the specified amount of time in ms, but script execution will continue
         * * "clear" - removes the highlighting unconditionally
         * * "clearall" - remove highlightings from all OCR objects
         * @param {string} color The color of the highlighting. Default is red.
         * @param {number} d The border thickness of the highlighting in pixels. Default is 2.
         * @returns {OCR.Result}
         */
        Highlight(showTime?, color:="Red", d:=2) {
            static Guis := Map()
            local x, y, w, h, key, oObj, GuiObj, iw, ih
            ; showTime unset => either highlights for 2s, or removes highlight
            ; showTime clear => removes highlight
            if IsSet(showTime) {
                if showTime = "clearall" {
                    for key, oObj in Guis { ; enum all OCR result objects
                        try oObj.GuiObj.Destroy()
                        SetTimer(oObj.TimerObj, 0)
                    }
                    Guis := Map()
                    return this
                } else if showTime = "clear" {
                    if Guis.Has(this) {
                        try Guis[this].GuiObj.Destroy()
                        SetTimer(Guis[this].TimerObj, 0)
                        Guis.Delete(this)
                    }
                    return this
                }
            }
    
            if !IsSet(showTime) {
                if Guis.Has(this) {
                    try Guis[this].GuiObj.Destroy()
                    SetTimer(Guis[this].TimerObj, 0)
                    Guis.Delete(this)
                    return this
                } else
                    showTime := 2000
            }
    
            x := this.x, y := this.y, w := this.w, h := this.h
            if this.HasProp("Relative") {
                if this.Relative.HasProp("CoordMode") {
                    if this.Relative.CoordMode = "Client"
                        WinGetClientPos(&rX, &rY,,, this.Relative.hWnd), x += rX, y += rY
                    else if this.Relative.CoordMode = "Window"
                        WinGetPos(&rX, &rY,,, this.Relative.hWnd), x += rX, y += rY
                }
                x += this.Relative.HasProp("x") ? this.Relative.x : 0
                y += this.Relative.HasProp("y") ? this.Relative.y : 0
            }
    
            if !Guis.Has(this) {
                Guis[this] := {}
                Guis[this].GuiObj := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08000000")
                Guis[this].TimerObj := ObjBindMethod(this, "Highlight", "clear")
            }
            GuiObj := Guis[this].GuiObj
            GuiObj.BackColor := color
            iw:= w+d, ih:= h+d, w:=w+d*2, h:=h+d*2, x:=x-d, y:=y-d
            WinSetRegion("0-0 " w "-0 " w "-" h " 0-" h " 0-0 " d "-" d " " iw "-" d " " iw "-" ih " " d "-" ih " " d "-" d, GuiObj.Hwnd)
            GuiObj.Show("NA x" . x . " y" . y . " w" . w . " h" . h)
    
            if showTime > 0 {
                Sleep(showTime)
                this.Highlight()
            } else if showTime < 0
                SetTimer(Guis[this].TimerObj, -Abs(showTime))
            return this
        }
        ClearHighlight() => this.Highlight("clear")
    
        /**
         * Clicks an object
         * If this object (the one Click is called from) contains a "Relative" property (this is
         * added by default with OCR.FromWindow) containing a hWnd property, then that window will be activated,
         * otherwise the Relative objects x/y properties values will be added to the x and y coordinates as offsets.
         */
        Click(WhichButton?, ClickCount?, DownOrUp?) {
            local x := this.x, y := this.y, w := this.w, h := this.h, mode := "Screen", hwnd
            if this.HasProp("Relative") {
                if this.Relative.HasProp("CoordMode") {
                    if this.Relative.CoordMode = "Window"
                        mode := "Window", hwnd := this.Relative.Hwnd
                    else if this.Relative.CoordMode = "Client"
                        mode := "Client", hwnd := this.Relative.Hwnd
                    if IsSet(hwnd) && !WinActive(hwnd) {
                        WinActivate(hwnd)
                        WinWaitActive(hwnd,,1)
                    }
                }
                x += this.Relative.HasProp("x") ? this.Relative.x : 0
                y += this.Relative.HasProp("y") ? this.Relative.y : 0
            }
            oldCoordMode := A_CoordModeMouse
            CoordMode "Mouse", mode
            Click(x+w//2, y+h//2, WhichButton?, ClickCount?, DownOrUp?)
            CoordMode "Mouse", oldCoordMode
        }
    
        /**
         * ControlClicks an object.
         * If the result object originates from OCR.FromWindow which captured only the client area,
         * then the result object will contain correct coordinates for the ControlClick. 
         * Coordinates will be adjusted to Client area from the CoordMode that the OCR happened in.
         * Otherwise, if additionally a WinTitle is provided then the coordinates are treated as Screen 
         * coordinates and converted to Client coordinates.
         * @param WinTitle If WinTitle is set, then the coordinates stored in Obj will be converted to
         * client coordinates and ControlClicked.
         */
        ControlClick(WinTitle?, WinText?, WhichButton?, ClickCount?, Options?, ExcludeTitle?, ExcludeText?) {
            local x := this.x, y := this.y, w := this.w, h := this.h, hWnd
            if this.HasProp("Relative") {
                x += this.Relative.HasProp("x") ? this.Relative.x : 0
                y += this.Relative.HasProp("y") ? this.Relative.y : 0
            }
            if this.HasProp("Relative") && this.Relative.HasProp("CoordMode") && (this.Relative.CoordMode = "Client" || this.Relative.CoordMode = "Window") {
                mode := this.Relative.CoordMode, hWnd := this.Relative.hWnd
                if mode = "Window" {
                    ; Window -> Client
                    RECT := Buffer(16, 0), pt := Buffer(8, 0)
                    DllCall("user32\GetWindowRect", "Ptr", hWnd, "Ptr", RECT)
                    winX := NumGet(RECT, 0, "Int"), winY := NumGet(RECT, 4, "Int")
                    NumPut("int", winX+x, "int", winY+y, pt)
                    DllCall("user32\ScreenToClient", "Ptr", hWnd, "Ptr", pt)
                    x := NumGet(pt,0,"int"), y := NumGet(pt,4,"int")
                }
            } else if IsSet(WinTitle) {
                hWnd := WinExist(WinTitle, WinText?, ExcludeTitle?, ExcludeText?)
                pt := Buffer(8), NumPut("int",x,pt), NumPut("int", y,pt,4)
                DllCall("ScreenToClient", "Int", Hwnd, "Ptr", pt)
                x := NumGet(pt,0,"int"), y := NumGet(pt,4,"int")
            } else
                throw TargetError("ControlClick needs to be called either after a OCR.FromWindow result or with a WinTitle argument")
                
            ControlClick("X" (x+w//2) " Y" (y+h//2), hWnd,, WhichButton?, ClickCount?, Options?)
        }
    
        OffsetCoordinates(offsetX?, offsetY?) {
            if !IsSet(offsetX) || !IsSet(offsetY) {
                if this.HasOwnProp("Relative") {
                    offsetX := this.Relative.HasProp("x") ? this.Relative.X : 0
                    offsetY := this.Relative.HasProp("y") ? this.Relative.Y : 0
                } else
                    throw Error("No Relative property found",, -1)
            }
            if offsetX = 0 && offsetY = 0
                return this
            local word
            for word in this.Words
                word.x += offsetX, word.y += offsetY, word.BoundingRect := {X:word.x, Y:word.y, W:word.w, H:word.h}
            return this
        }
    }

    /**
     * Returns an OCR results object for an image file. Locations of the words will be relative to
     * the top left corner of the image.
     * @param FileName Either full or relative (to A_WorkingDir) path to the file.
     * @param lang OCR language. Default is first from available languages.
     * @param transform Either a scale factor number, or an object {scale:Float, grayscale:Boolean, invertcolors:Boolean, monochrome:0-255, rotate: 0 | 90 | 180 | 270, flip: 0 | "x" | "y"}
     * @returns {OCR.Result} 
     */
    static FromFile(FileName, Options:=0) {
        if !(fe := FileExist(FileName)) or InStr(fe, "D")
            throw TargetError("File `"" FileName "`" doesn't exist", -1)
        GUID := this.CLSIDFromString(this.IID_IRandomAccessStream)
        DllCall("ShCore\CreateRandomAccessStreamOnFile", "wstr", FileName, "uint", Read := 0, "ptr", GUID, "ptr*", IRandomAccessStream:=this.IBase())
        if IsObject(Options) && !Options.HasProp("Decoder")
            Options.Decoder := this.Vtbl_GetDecoder.HasOwnProp(ext := StrSplit(FileName, ".")[-1]) ? ext : ""
        return this(IRandomAccessStream, Options)
    }

    /**
     * Returns an array of OCR results objects for a PDF file. Locations of the words will be relative to
     * the top left corner of the PDF page.
     * @param FileName Either full or relative (to A_WorkingDir) path to the file.
     * @param Options Optional: OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     * @param Start Optional: Page number to start from. Default is first page.
     * @param End Optional: Page number to end with (included). Default is last page.
     * @param Password Optional: PDF password.
     * @returns {OCR.Result} 
     */
    static FromPDF(FileName, Options:=0, Start:=1, End?, Password:="") {
        this.__ExtractNamedParameters(Options, "lang", &lang, "start", &Start, "end", &End, "password", &Password)
        if !(fe := FileExist(FileName)) or InStr(fe, "D")
            throw TargetError("File `"" FileName "`" doesn't exist", -1)

        DllCall("ShCore\CreateRandomAccessStreamOnFile", "wstr", FileName, "uint", Read := 0, "ptr", GUID := this.CLSIDFromString(this.IID_IRandomAccessStream), "ptr*", IRandomAccessStream:=ComValue(13,0))
        PdfDocument := this.__OpenPdfDocument(IRandomAccessStream, Password)
        this.CloseIClosable(IRandomAccessStream)
        if !IsSet(End) {
            ComCall(7, PdfDocument, "uint*", &End:=0) ; GetPageCount
            if !End
                throw Error("Unable to get PDF page count", -1)
        }
        local results := []
        Loop (End+1-Start)
            results.Push(this.FromPDFPage(PdfDocument, Start+(A_Index-1), Options))
        return results
    }

    static GetPdfPageCount(FileName, Password:="") {
        DllCall("ShCore\CreateRandomAccessStreamOnFile", "wstr", FileName, "uint", Read := 0, "ptr", GUID := this.CLSIDFromString(this.IID_IRandomAccessStream), "ptr*", IRandomAccessStream:=ComValue(13,0))
        PdfDocument := this.__OpenPdfDocument(IRandomAccessStream, Password)
        this.CloseIClosable(IRandomAccessStream)
        ComCall(7, PdfDocument, "uint*", &PageCount:=0) ; GetPageCount
        if !PageCount
            throw Error("Unable to get PDF page count", -1)
        
        return PageCount
    }

    ; Returns {Width, Height, Rotation, PreferredZoom}
    static GetPdfPageProperties(FileName, Page, Password:="") {
        DllCall("ShCore\CreateRandomAccessStreamOnFile", "wstr", FileName, "uint", Read := 0, "ptr", GUID := this.CLSIDFromString(this.IID_IRandomAccessStream), "ptr*", IRandomAccessStream:=ComValue(13,0))
        PdfDocument := this.__OpenPdfDocument(IRandomAccessStream, Password)
        this.CloseIClosable(IRandomAccessStream)
        ComCall(6, PdfDocument, "uint", Page-1, "ptr*", PdfPage:=ComValue(13, 0)) ; GetPage
        ComCall(10, PdfPage, "ptr*", Size:=Buffer(8, 0)) ; Size
        ComCall(12, PdfPage, "uint*", &Rotation:=0)
        ComCall(12, PdfPage, "float*", &PreferredZoom:=0)
        return {Width: NumGet(Size, 0, "float"), Height: NumGet(size, 4, "float"), Rotation: Rotation*90, PreferredZoom:PreferredZoom}
    }

    /**
     * Returns an OCR result object for a PDF page. Locations of the words will be relative to
     * the top left corner of the PDF page.
     * @param FileName Either full or relative (to A_WorkingDir) path to the file.
     * @param Page The page number to OCR.
     * @param Options Optional: OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     * @param Password Optional: PDF password.
     * @returns {OCR.Result} 
     */
    static FromPDFPage(FileName, Page, Options:=0, Password:="") {
        local scale := 1, x := 0, y := 0, w := 0, h := 0
        if IsObject(Options)
            Options := Options.Clone()
        this.__ExtractNamedParameters(Options, "Password", &Password, "scale", &scale, "x", &x, "y", &y, "w", &w, "h", &h)
        if FileName is String {
            if !(fe := FileExist(FileName)) or InStr(fe, "D")
                throw TargetError("File `"" FileName "`" doesn't exist", -1)
            GUID := this.CLSIDFromString(this.IID_IRandomAccessStream)
            DllCall("ShCore\CreateRandomAccessStreamOnFile", "wstr", FileName, "uint", Read := 0, "ptr", GUID, "ptr*", IRandomAccessStream:=ComValue(13, 0))
            PdfDocument := this.__OpenPdfDocument(IRandomAccessStream, Password)
        } else
            PdfDocument := FileName
        ComCall(6, PdfDocument, "uint", Page-1, "ptr*", PdfPage:=ComValue(13, 0)) ; GetPage
        InMemoryRandomAccessStream := this.CreateClass("Windows.Storage.Streams.InMemoryRandomAccessStream")
        PdfPageRenderOptions := this.CreateClass("Windows.Data.Pdf.PdfPageRenderOptions")
        ComCall(15, PdfPageRenderOptions, "uint", true) ; IsIgnoringHighContrast
        if x || y || w || h {
            rect := Buffer(16, 0), NumPut("float", x, "float", y, "float", w, "float", h, rect)
            ComCall(7, PdfPageRenderOptions, "ptr", rect) ; put_SourceRect
            Options.w := Options.w*scale, Options.h := Options.h*scale
            Options.DeleteProp("x"), Options.DeleteProp("y"), Options.DeleteProp("w"), Options.DeleteProp("h")
        }
        if (scale != 1) {
            ComCall(10, PdfPage, "ptr", Size:=Buffer(8, 0)) ; get_Size
            ComCall(9, PdfPageRenderOptions, "uint", Floor((w || NumGet(size, 0, "float"))*scale)) ; put_DestinationWidth
            ComCall(11, PdfPageRenderOptions, "uint", Floor((h || NumGet(size, 4, "float"))*scale)) ; put_DestinationHeight
            Options.DeleteProp("scale")
        }
        ComCall(7, PdfPage, "ptr", InMemoryRandomAccessStream, "ptr", PdfPageRenderOptions, "ptr*", asyncInfo:=ComValue(13, 0)) ; RenderWithOptionsToStreamAsync
        this.WaitForAsync(&asyncInfo)
        if FileName is String
            this.CloseIClosable(IRandomAccessStream)
        PdfPage := "", PdfDocument := "", IRandomAccessStream := ""
        OcrResult := this(InMemoryRandomAccessStream, Options)
        if scale != 1
            this.NormalizeCoordinates(OcrResult, scale)
        return OcrResult
    }

    /**
     * Returns an OCR results object for a given window. Locations of the words will be relative
     * using the CoordMode from A_CoordModePixel (default is Client). 
     * The window from where the image was captured is stored in Result.Relative.hWnd
     * Additionally, Result.Relative.CoordMode is stored (the A_CoordModePixel at the time of OCR).
     * @param WinTitle A window title or other criteria identifying the target window.
     * @param Options Optional: OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     * Additionally for FromWindow the options may include:
     *      mode:  Different methods of capturing the window. 
     *        0 = uses GetDC with BitBlt
     *        1 = same as 0 but window transparency is turned off beforehand with WinSetTransparent
     *        2 = uses PrintWindow. 
     *        3 = same as 1 but window transparency is turned off beforehand with WinSetTransparent
     *        4 = uses PrintWindow with undocumented PW_RENDERFULLCONTENT flag, allowing capture of hardware-accelerated windows
     *        5 = uses Direct3D11 from UWP Windows.Graphics.Capture (slowest option, but may work with games) 
     *             This may draw a yellow border around the target window in older Windows versions.
     * @param WinText Additional window criteria.
     * @param ExcludeTitle Additional window criteria.
     * @param ExcludeText Additional window criteria.
     * @returns {OCR.Result} 
     */
    static FromWindow(WinTitle:="", Options:=0, WinText:="", ExcludeTitle:="", ExcludeText:="") {
        local result, coordsmode := A_CoordModePixel, onlyClientArea := coordsMode = "Client", mode := 4, X := 0, Y := 0, W := 0, H := 0, sX, sY, hBitMap, hwnd, customRect := 0, transform := 0
        if !Options && Type(WinTitle) = "Object"
            Options := WinTitle, WinTitle := ""
        if IsObject(Options)
            Options := Options.Clone()
        this.__ExtractTransformParameters(Options, &transform)
        this.__ExtractNamedParameters(Options, "x", &x, "y", &y, "w", &w, "width", &w, "h", &h, "height", &h, "mode", &mode, "WinTitle", &WinTitle, "WinText", &WinText, "ExcludeTitle", &ExcludeTitle, "ExcludeText", &ExcludeText)
        this.__DeleteProps(Options, "x", "y", "w", "width", "h", "height", "scale", "mode")
        if (x !=0 || y != 0 || w != 0 || h != 0)
            customRect := 1
        if !(hWnd := WinExist(WinTitle, WinText, ExcludeTitle, ExcludeText))
            throw TargetError("Target window not found", -1)
        if DllCall("IsIconic", "uptr", hwnd)
            DllCall("ShowWindow", "uptr", hwnd, "int", 4)
        if mode < 4 && mode&1 {
            oldStyle := WinGetExStyle(hwnd), i := 0
            WinSetTransparent(255, hwnd)
            While (WinGetTransparent(hwnd) != 255 && ++i < 30)
                Sleep 100
        }

        WinGetPos(&wX, &wY, &wW, &wH, hWnd)
        If onlyClientArea {
            WinGetClientPos(&cX, &cY, &cW, &cH, hWnd)
            W := W || cW, H := H || cH, sX := X + cX, sY := Y + cY  ; Calculate final X and Y screen coordinates
        } else {
            W := W || wW, H := H || wH, sX := X + wX, sY := Y + wY
        }

        if mode = 5 {
            /*
                If we are capturing the whole window, then WinGetPos/MouseGetPos might include hidden borders.
                Eg (0,0) might be (-11, -11) for Direct3D, meaning (11,11) by WinGetPos is (0,0) for Direct3D.
                These offsets are calculated and stored in offsetX, offsetY, and if only the window
                area is captured then the result object coordinates are adjusted accordingly.

                If the SoftwareBitmap needs to be transformed in any way (eg scale or custom rect is
                provided) then we need to offset coordinates and possibly width/height as well.

            */
            SoftwareBitmap := this.CreateDirect3DSoftwareBitmapFromWindow(hWnd)

            local sbW := SoftwareBitmap.W, sbH := SoftwareBitmap.H, sbX := SoftwareBitmap.X, sbY := SoftwareBitmap.Y
            local offsetX := 0, offsetY := 0

            if transform.scale != 1 || transform.rotate || transform.flip || customRect || onlyClientArea {
                ; The bounds need to fit inside the SoftwareBitmap bounds, so possibly X,Y need to be adjusted along with W,H
                local tX := X, tY := Y, tW := W, tH := H
                if onlyClientArea
                    tX -= SoftwareBitmap.X-cX, tY -= SoftwareBitmap.Y-cY
                else
                    tX -= SoftwareBitmap.X-wX, tY -= SoftwareBitmap.Y-wY
                if tX < 0 ; If resulting coordinates are negative then adjust width and height accordingly 
                    tW += tX, offsetX := -tX, tX := 0
                if tY < 0
                    tH += tY, offsetY := -tY, tY := 0
                tW := Min(sbW-tX, tW), tH := Min(sbH-tY, tH)

                SoftwareBitmap := this.TransformSoftwareBitmap(SoftwareBitmap, &sbW, &sbH, transform.scale, transform.rotate, transform.flip, tX, tY, tW, tH)
                this.__DeleteProps(Options, "scale", "rotate", "flip")
            } else
                offsetX := sbX-wX, offsetY := sbY-wY
            result := this(SoftwareBitmap, Options)
        } else {
            hBitMap := this.CreateHBitmap(X, Y, W, H, {hWnd:hWnd, onlyClientArea:onlyClientArea, mode:(mode//2)}, transform.scale)
            if mode&1
                WinSetExStyle(oldStyle, hwnd)
            SoftwareBitmap := this.HBitmapToSoftwareBitmap(hBitMap,, transform)
            this.__DeleteProps(Options, "invertcolors", "grayscale", "monochrome")
            result := this(SoftwareBitmap, Options)
        }

        result.Relative := {CoordMode:coordsmode, hWnd:hWnd}
        if coordsmode = "Screen"
            x += sX, y += sY
        this.NormalizeCoordinates(result, transform.scale, x, y)
        if mode = 5 && !onlyClientArea
            result.OffsetCoordinates(offsetX, offsetY)
        return result
    }

    /**
     * Returns an OCR results object for the specified monitor. Locations of the words will be relative to
     * the primary screen (CoordMode "Screen"), even if a secondary monitor is being captured.
     * @param Monitor Optional: The monitor from which to get the desktop area. Default is primary monitor.
     *   If screen scaling between monitors differs, then use DllCall("SetThreadDpiAwarenessContext", "ptr", -3)
     * @param Options Optional: OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     * @returns {OCR.Result} 
     */
    static FromMonitor(Monitor?, Options:=0) {
        if !Options && IsSet(Monitor) && IsObject(Monitor)
            Options := Monitor, Monitor := unset
        this.__ExtractNamedParameters(Options, "Monitor", &Monitor)
        MonitorGet(monitor?, &Left, &Top, &Right, &Bottom)
        return this.FromRect(Left, Top, Right-Left, Bottom-Top, Options)
    }

    /**
     * Returns an OCR results object for the whole virtual screen. Locations of the words will be relative to
     * the primary screen (CoordMode "Screen").
     * @param Options Optional: OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     *   If screen scaling between monitors differs, then use DllCall("SetThreadDpiAwarenessContext", "ptr", -3)
     * @returns {OCR.Result}
     */
    static FromDesktop(Options:=0) => this.FromRect(SysGet(76), SysGet(77), SysGet(78), SysGet(79), Options)

    /**
     * Returns an OCR results object for a region of the screen. Locations of the words will be relative
     * to the screen.
     * @param x Screen x coordinate
     * @param y Screen y coordinate
     * @param w Region width. Maximum is OCR.MaxImageDimension; minimum is 40 pixels (source: user FanaticGuru in AutoHotkey forums), smaller images will be scaled to at least 40 pixels.
     * @param h Region height. Maximum is OCR.MaxImageDimension; minimum is 40 pixels, smaller images will be scaled accordingly.
     * @param Options OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     * @returns {OCR.Result} 
     */
    static FromRect(x, y, w, h, Options:=0) {
        local transform := 0, result
        if IsObject(Options)
            Options := Options.Clone()
        this.__ExtractTransformParameters(Options, &transform)
        this.__DeleteProps(Options, "scale", "invertcolors", "grayscale")
        local scale := transform.scale
            , hBitmap := this.CreateHBitmap(X, Y, W, H,, scale)
            , SoftwareBitmap := this.HBitmapToSoftwareBitmap(hBitmap,, transform)
            , result := this(SoftwareBitmap, Options)
        return this.NormalizeCoordinates(result, scale, x, y)
    }

    /**
     * Returns an OCR results object from a bitmap. Locations of the words will be relative
     * to the top left corner of the bitmap.
     * @param Bitmap A pointer to a GDIP Bitmap object, or HBITMAP, or an object with a ptr property
     *  set to one of the two.
     * @param Options OCR options {lang, scale, grayscale, invertcolors, rotate, flip, x, y, w, h, decoder}. 
     * @param hDC Optional: a device context for the bitmap. If omitted then the screen DC is used.
     * @returns {OCR.Result} 
     */
    static FromBitmap(Bitmap, Options:=0, hDC?) {
        local result, pDC, hBitmap, hBM2, oBM, oBM2, pBitmapInfo := Buffer(32, 0), W, H, scale, transform := 0
        if IsObject(Options)
            Options := Options.Clone()
        this.__ExtractTransformParameters(Options, &transform)
        scale := transform.scale
        this.__ExtractNamedParameters(Options, "hDC", &hDC)
        this.__DeleteProps(Options, "scale", "invertcolors", "grayscale")
        if !DllCall("GetObject", "ptr", Bitmap, "int", pBitmapInfo.Size, "ptr", pBitmapInfo) {
            DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "UPtr", Bitmap, "UPtr*", &hBitmap:=0, "Int", 0xffffffff)
            DllCall("GetObject", "ptr", hBitmap, "int", pBitmapInfo.Size, "ptr", pBitmapInfo)
            Bitmap := 0 ; Marks hBitmap to be deleted afterwards
        } else
            hBitmap := Bitmap

        W := NumGet(pBitmapInfo, 4, "int"), H := NumGet(pBitmapInfo, 8, "int")

        if scale != 1 || (W && H && (W < 40 || H < 40)) {
            sW := Ceil(W * scale), sH := Ceil(H * scale)

            hDC := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
            , oBM := DllCall("SelectObject", "Ptr", hDC, "Ptr", hBitmap, "Ptr")
            , pDC := DllCall("CreateCompatibleDC", "Ptr", hDC, "Ptr")
            , hBM2 := DllCall("CreateCompatibleBitmap", "Ptr", hDC, "Int", Max(40, sW), "Int", Max(40, sH), "Ptr")
            , oBM2 := DllCall("SelectObject", "Ptr", pDC, "Ptr", hBM2, "Ptr")
            if sW < 40 || sH < 40 ; Fills the bitmap so it's at least 40x40, which seems to improve recognition
                DllCall("StretchBlt", "Ptr", pDC, "Int", 0, "Int", 0, "Int", Max(40,sW), "Int", Max(40,sH), "Ptr", hDC, "Int", 0, "Int", 0, "Int", 1, "Int", 1, "UInt", 0x00CC0020 | this.CAPTUREBLT) ; SRCCOPY. 
            PrevStretchBltMode := DllCall("SetStretchBltMode", "Ptr", PDC, "Int", 3, "Int") ; COLORONCOLOR
            , DllCall("StretchBlt", "Ptr", pDC, "Int", 0, "Int", 0, "Int", sW, "Int", sH, "Ptr", hDC, "Int", 0, "Int", 0, "Int", W, "Int", H, "UInt", 0x00CC0020 | this.CAPTUREBLT) ; SRCCOPY
            , DllCall("SetStretchBltMode", "Ptr", PDC, "Int", PrevStretchBltMode)
            , DllCall("SelectObject", "Ptr", pDC, "Ptr", oBM2)
            , DllCall("SelectObject", "Ptr", hDC, "Ptr", oBM)
            , DllCall("DeleteDC", "Ptr", hDC)
            SoftwareBitmap := this.HBitmapToSoftwareBitmap(hBM2, pDC, transform)
            result := this(SoftwareBitmap, Options)
            this.NormalizeCoordinates(result, scale)
            DllCall("DeleteDC", "Ptr", pDC)
            , DllCall("DeleteObject", "UPtr", hBM2)
            goto End
        }
        result := this(this.HBitmapToSoftwareBitmap(hBitmap, hDC?, transform), Options)
        End:
        if !Bitmap
            DllCall("DeleteObject", "UPtr", hBitmap)
        return result
    } 

    /**
     * Returns all available languages as a string, where the languages are separated by newlines.
     * @returns {String} 
     */
    static GetAvailableLanguages() {
        ComCall(7, this.OcrEngineStatics, "ptr*", &LanguageList := 0)   ; AvailableRecognizerLanguages
        ComCall(7, LanguageList, "int*", &count := 0)   ; count
        Loop count {
            ComCall(6, LanguageList, "int", A_Index - 1, "ptr*", &Language := 0)   ; get_Item
            ComCall(6, Language, "ptr*", &hText := 0)
            buf := DllCall("Combase.dll\WindowsGetStringRawBuffer", "ptr", hText, "uint*", &length := 0, "ptr")
            text .= StrGet(buf, "UTF-16") "`n"
            this.DeleteHString(hText)
            ObjRelease(Language)
        }
        ObjRelease(LanguageList)
        return text
    }

    /**
     * Loads a new language which will be used with subsequent OCR calls.
     * @param {string} lang OCR language. Default is first from available languages.
     * @returns {void} 
     */
    static LoadLanguage(lang:="FirstFromAvailableLanguages") {
        local hString, Language:=ComValue(13, 0), OcrEngine:=ComValue(13, 0)
        if this.HasOwnProp("CurrentLanguage") && this.HasOwnProp("OcrEngine") && this.CurrentLanguage = lang
            return
        if HasMethod(lang)
            lang := lang()
        if (lang = "FirstFromAvailableLanguages")
            ComCall(10, this.OcrEngineStatics, "ptr*", OcrEngine)   ; TryCreateFromUserProfileLanguages
        else {
            hString := this.CreateHString(lang)
            , ComCall(6, this.LanguageFactory, "ptr", hString, "ptr*", Language)   ; CreateLanguage
            , this.DeleteHString(hString)
            , ComCall(9, this.OcrEngineStatics, "ptr", Language, "ptr*", OcrEngine)   ; TryCreateFromLanguage
        }
        if (OcrEngine.ptr = 0)
            Throw Error(lang = "FirstFromAvailableLanguages" ? "Failed to use FirstFromAvailableLanguages for OCR:`nmake sure the primary language pack has OCR capabilities installed.`n`nAlternatively try `"en-us`" as the language." : "Can not use language `"" lang "`" for OCR, please install language pack.")
        this.OcrEngine := OcrEngine, this.CurrentLanguage := lang
    }

    /**
     * Returns a bounding rectangle {x,y,w,h} for the provided Word objects
     * @param words Word object arguments (at least 1)
     * @returns {Object}
     */
    static WordsBoundingRect(words*) {
        if !words.Length
            throw ValueError("This function requires at least one argument", -1)
        local X1 := 100000000, Y1 := 100000000, X2 := -100000000, Y2 := -100000000, word
        for word in words {
            X1 := Min(word.x, X1), Y1 := Min(word.y, Y1), X2 := Max(word.x+word.w, X2), Y2 := Max(word.y+word.h, Y2)
        }
        return {X:X1, Y:Y1, W:X2-X1, H:Y2-Y1, X2:X2, Y2:Y2}
    }
    
    /**
     * Waits text to appear on screen. If the method is successful, then Func's return value is returned.
     * Otherwise nothing is returned.
     * @param needle The searched text
     * @param {number} timeout Timeout in milliseconds. Less than 0 is indefinite wait (default)
     * @param func The function to be called for the OCR. Default is OCR.FromDesktop
     * @param casesense Text comparison case-sensitivity
     * @param comparefunc A custom string compare/search function, that accepts two arguments: haystack and needle.
     *      Default is InStr. If a custom function is used, then casesense is ignored.
     * @returns {OCR.Result} 
     */
    static WaitText(needle, timeout:=-1, func?, casesense:=False, comparefunc?) {
        local endTime := A_TickCount+timeout, result, line, total
        if !IsSet(func)
            func := this.FromDesktop
        if !IsSet(comparefunc)
            comparefunc := InStr.Bind(,,casesense)
        While timeout > 0 ? (A_TickCount < endTime) : 1 {
            result := func(), total := ""
            for line in result.Lines
                total .= line.Text "`n"
            if comparefunc(Trim(total, "`n"), needle)
                return result
        }
        return
    }

    /**
     * Returns word clusters using a two-dimensional DBSCAN algorithm
     * @param objs An array of objects (Words, Lines etc) to cluster. Must have x, y, w, h and Text properties.
     * @param eps_x Optional epsilon value for x-axis. Default is infinite.
     * This is unused if compareFunc is provided.
     * @param eps_y Optional epsilon value for y-axis. Default is median height of objects divided by two.
     * This is unused if compareFunc is provided.
     * @param minPts Optional minimum cluster size.
     * @param compareFunc Optional comparison function to judge the minimum distance between objects
     * to consider it a cluster. Must accept two objects to compare.
     * Default comparison function determines whether the difference of middle y-coordinates of 
     * the objects are less than epsilon-y, and whether objects are less than eps_x apart on the x-axis.
     * 
     * Eg `(p1, p2) => ((Abs(p1.y+p1.h-p2.y) < 5 || Abs(p2.y+p2.h-p1.y) < 5) && ((p1.x >= p2.x && p1.x <= (p2.x+p2.w)) || ((p1.x+p1.w) >= p2.x && (p1.x+p1.w) <= (p2.x+p2.w))))`
     * will cluster objects if they are located on top of eachother on the x-axis, and less than 5 pixels
     * apart in the y-axis.
     * @param noise If provided, then will be set to an array of clusters that didn't satisfy minPts
     * @returns {Array} Array of objects with {x,y,w,h,Text,Words} properties
     */
    static Cluster(objs, eps_x:=-1, eps_y:=-1, minPts:=1, compareFunc?, &noise?) {
        local clusters := [], start := 0, cluster, word
        visited := Map(), clustered := Map(), C := [], c_n := 0, sum := 0, noise := IsSet(noise) && (noise is Array) ? noise : []
        if !IsObject(objs) || !(objs is Array)
            throw ValueError("objs argument must be an Array", -1)
        if !objs.Length
            return []
        if IsSet(compareFunc) && !HasMethod(compareFunc)
            throw ValueError("compareFunc must be a valid function", -1)

        if !IsSet(compareFunc) {
            if (eps_y < 0) {
                for point in objs
                    sum += point.h
                eps_y := (sum // objs.Length) // 2
            }
            compareFunc := (p1, p2) => Abs(p1.y+p1.h//2-p2.y-p2.h//2)<eps_y && (eps_x < 0 || (Abs(p1.x+p1.w-p2.x)<eps_x || Abs(p1.x-p2.x-p2.w)<eps_x))
        }

        ; DBSCAN adapted from https://github.com/ninopereira/DBSCAN_1D
        for point in objs {
            visited[point] := 1, neighbourPts := [], RegionQuery(point)
            if !clustered.Has(point) {
                C.Push([]), c_n += 1, C[c_n].Push(point), clustered[point] := 1
                ExpandCluster(point)
            }
            if C[c_n].Length < minPts
                noise.Push(C[c_n]), C.RemoveAt(c_n), c_n--
        }

        ; Sort clusters by x-coordinate, get cluster bounding rects, and concatenate word texts
        for cluster in C {
            this.SortArray(cluster,,"x")
            br := this.Common(), br.DefineProp("BoundingRect", {value:this.WordsBoundingRect(cluster*)}), br.DefineProp("Words", {value:cluster}), br.DefineProp("Text", {value: ""})
            for word in cluster
                br.Text .= word.Text " "
            br.Text := RTrim(br.Text)
            clusters.Push(br)
        }
        ; Sort clusters/lines by y-coordinate
        this.SortArray(clusters,,"y")
        return clusters

        ExpandCluster(P) {
            local point
            for point in neighbourPts {
                if !visited.Has(point) {
                    visited[point] := 1, RegionQuery(point)
                    if !clustered.Has(point)
                        C[c_n].Push(point), clustered[point] := 1
                }
            }
        }

        RegionQuery(P) {
            local point
            for point in objs
                if !visited.Has(point)
                    if compareFunc(P, point)
                        neighbourPts.Push(point)
        }
    }

    /**
     * Sorts an array in-place, optionally by object keys or using a callback function.
     * @param arr The array to be sorted
     * @param OptionsOrCallback Optional: either a callback function, or one of the following:
     * 
     *     N => array is considered to consist of only numeric values. This is the default option.
     *     C, C1 or COn => case-sensitive sort of strings
     *     C0 or COff => case-insensitive sort of strings
     * 
     *     The callback function should accept two parameters elem1 and elem2 and return an integer:
     *     Return integer < 0 if elem1 less than elem2
     *     Return 0 is elem1 is equal to elem2
     *     Return > 0 if elem1 greater than elem2
     * @param Key Optional: Omit it if you want to sort a array of primitive values (strings, numbers etc).
     *     If you have an array of objects, specify here the key by which contents the object will be sorted.
     * @returns {Array}
     */
    static SortArray(arr, optionsOrCallback:="N", key?) {
        if (arr.Length < 2)
            return this
        if HasMethod(optionsOrCallback)
            compareFunc := optionsOrCallback, optionsOrCallback := ""
        else {
            if InStr(optionsOrCallback, "N")
                compareFunc := IsSet(key) ? NumericCompareKey.Bind(key) : NumericCompare
            if RegExMatch(optionsOrCallback, "i)C(?!0)|C1|COn")
                compareFunc := IsSet(key) ? StringCompareKey.Bind(key,,True) : StringCompare.Bind(,,True)
            if RegExMatch(optionsOrCallback, "i)C0|COff")
                compareFunc := IsSet(key) ? StringCompareKey.Bind(key) : StringCompare
            if InStr(optionsOrCallback, "Random") {
                len := arr.Length
                Loop len-1 {
                    i := len + 1 - A_Index
                    j := Random(1, i)
                    if (j != i)
                        tmp := arr[i], arr[i] := arr[j], arr[j] := tmp
                }
                return arr
            }
            if !IsSet(compareFunc)
                throw ValueError("No valid options provided!", -1)
        }
        QuickSort(1, arr.Length)
        if RegExMatch(optionsOrCallback, "i)R(?!a)")
            this.ReverseArray(arr)
        if InStr(optionsOrCallback, "U")
            arr := this.UniqueArray(arr)
        return arr

        NumericCompare(left, right) => (left > right) - (left < right)
        NumericCompareKey(key, left, right) => ((f1 := left.HasProp("__Item") ? left[key] : left.%key%), (f2 := right.HasProp("__Item") ? right[key] : right.%key%), (f1 > f2) - (f1 < f2))
        StringCompare(left, right, casesense := False) => StrCompare(left "", right "", casesense)
        StringCompareKey(key, left, right, casesense := False) => StrCompare((left.HasProp("__Item") ? left[key] : left.%key%) "", (right.HasProp("__Item") ? right[key] : right.%key%) "", casesense)

        ; In-place quicksort (Hoare-style partition with middle pivot)
        QuickSort(left, right) {
            i := left
            j := right
            pivot := arr[(left + right) // 2]

            while (i <= j) {
                while (compareFunc(arr[i], pivot) < 0)
                    i++
                while (compareFunc(arr[j], pivot) > 0)
                    j--
                if (i <= j) {
                    temp := arr[i], arr[i] := arr[j], arr[j] := temp
                    i++, j--
                }
            }
            if (left < j)
                QuickSort(left, j)
            if (i < right)
                QuickSort(i, right)
        }
    }
    ; Reverses the array in-place
    static ReverseArray(arr) {
        local len := arr.Length + 1, max := (len // 2), i := 0
        while ++i <= max
            temp := arr[len - i], arr[len - i] := arr[i], arr[i] := temp
        return arr
    }
    ; Returns a new array with only unique values
    static UniqueArray(arr) {
        local unique := Map()
        for v in arr
            unique[v] := 1
        return [unique*]
    }

    ; Returns a one-dimensional array from a multi-dimensional array
    static FlattenArray(arr) {
        local r := []
        for v in arr {
            if v is Array
                r.Push(this.FlattenArray(v)*)
            else
                r.Push(v)
        }
        return r
    }

    ;; Only internal methods ahead

    ; Scales and optionally crops a SoftwareBitmap. Crop parameters need to not be scale-adjusted.
    ; Rotation can be clockwise 0, 90, 180, or 270 degrees
    ; Flip: 0 = no flip, 1 = around y-axis, 2 = around x-axis
    static TransformSoftwareBitmap(SoftwareBitmap, &sbW, &sbH, scale:=1, rotate:=0, flip:=0, X?, Y?, W?, H?) {
        InMemoryRandomAccessStream := this.SoftwareBitmapToRandomAccessStream(SoftwareBitmap)

        ComCall(this.Vtbl_GetDecoder.png, this.BitmapDecoderStatics, "ptr", DecoderGUID:=Buffer(16))
        ComCall(15, this.BitmapDecoderStatics, "ptr", DecoderGUID, "ptr", InMemoryRandomAccessStream, "ptr*", BitmapDecoder:=ComValue(13,0))   ; CreateAsync
        this.WaitForAsync(&BitmapDecoder)

        BitmapFrameWithSoftwareBitmap := ComObjQuery(BitmapDecoder, IBitmapFrameWithSoftwareBitmap := "{FE287C9A-420C-4963-87AD-691436E08383}")
        BitmapFrame := ComObjQuery(BitmapDecoder, IBitmapFrame := "{72A49A1C-8081-438D-91BC-94ECFC8185C6}")

        BitmapTransform := this.CreateClass("Windows.Graphics.Imaging.BitmapTransform")

        if IsSet(W) && W
            sbW := Min(sbW, W)
        if IsSet(H) && H
            sbH := Min(sbH, H)
        local sW := Floor(sbW*scale), sH := Floor(sbH*scale), intermediate
        if scale != 1 {
            ; First the bitmap is scaled, then cropped
            ComCall(7, BitmapTransform, "uint", sW) ; put_ScaledWidth
            ComCall(9, BitmapTransform, "uint", sH) ; put_ScaledHeight
        }
        if rotate {
            ComCall(15, BitmapTransform, "uint", rotate//90) ; put_Rotation
            if rotate = 90 || rotate = 270
                intermediate := sW, sW := sH, sH := intermediate
        }
        if flip
            ComCall(13, BitmapTransform, "uint", flip) ; put_Flip

        if (IsSet(X) && X != 0) || (IsSet(Y) && Y != 0) || IsSet(W) || IsSet(H)  {
            bounds := Buffer(16,0), NumPut("int", Floor(X*scale), "int", Floor(Y*scale), "int", Floor(sbW*scale), "int", Floor(sbH*scale), bounds)
            ComCall(17, BitmapTransform, "ptr", bounds) ; put_Bounds
        }
        ComCall(8, BitmapFrame, "uint*", &BitmapPixelFormat:=0) ; get_BitmapPixelFormat
        ComCall(9, BitmapFrame, "uint*", &BitmapAlphaMode:=0) ; get_BitmapAlphaMode
        ComCall(8, BitmapFrameWithSoftwareBitmap, "uint", BitmapPixelFormat, "uint", BitmapAlphaMode, "ptr", BitmapTransform, "uint", IgnoreExifOrientation := 0, "uint", DoNotColorManage := 0, "ptr*", SoftwareBitmap:=ComValue(13,0)) ; GetSoftwareBitmapTransformedAsync

        this.WaitForAsync(&SoftwareBitmap)
        ; this.CloseIClosable(BitmapFrameWithSoftwareBitmap) ; Implemented, but is it necessary?
        this.CloseIClosable(InMemoryRandomAccessStream)
        sbW := sW, sbH := sH
        return SoftwareBitmap
    }

    static CreateDIBSection(w, h, hdc?, bpp:=32, &ppvBits:=0) {
        local hdc2 := IsSet(hdc) ? hdc : DllCall("GetDC", "Ptr", 0, "UPtr")
        , bi := Buffer(40, 0), hbm
        NumPut("int", 40, "int", w, "int", h, "ushort", 1, "ushort", bpp, "int", 0, bi)
        hbm := DllCall("CreateDIBSection", "uint", hdc2, "ptr" , bi, "uint" , 0, "uint*", &ppvBits:=0, "uint" , 0, "uint" , 0)
        if !IsSet(hdc)
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc2)
        return hbm
    }

    /**
     * Creates an hBitmap of a region of the screen or a specific window
     * @param X Captured rectangle X coordinate. This is relative to the screen unless hWnd is specified,
     *  in which case it may be relative to the window/client
     * @param Y Captured rectangle Y coordinate.
     * @param W Captured rectangle width.
     * @param H Captured rectangle height.
     * @param {Integer|Object} hWnd Window handle which to capture. Coordinates will be relative to the window. 
     *  hWnd may also be an object {hWnd, onlyClientArea, mode} where onlyClientArea:1 means the client area will be captured instead of the whole window (and X, Y will also be relative to client)
     *  mode 0 uses GetDC + StretchBlt, mode 1 uses PrintWindow, mode 2 uses PrintWindow with undocumented PW_RENDERFULLCONTENT flag. 
     *  Default is mode 2.
     * @param {Integer} scale 
     * @returns {OCR.IBase} 
     */
    static CreateHBitmap(X, Y, W, H, hWnd:=0, scale:=1) {
        local sW := Ceil(W*scale), sH := Ceil(H*scale), onlyClientArea := 0, mode := 2, HDC, obm, hbm, pdc, hbm2
        if hWnd {
            if IsObject(hWnd)
                onlyClientArea := hWnd.HasOwnProp("onlyClientArea") ? hWnd.onlyClientArea : onlyClientArea, mode := hWnd.HasOwnProp("mode") ? hWnd.mode : mode, hWnd := hWnd.hWnd
            HDC := DllCall("GetDCEx", "Ptr", hWnd, "Ptr", 0, "Int", 2|!onlyClientArea, "Ptr")
            if mode > 0 {
                PDC := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
                HBM := DllCall("CreateCompatibleBitmap", "Ptr", HDC, "Int", Max(40,X+W), "Int", Max(40,Y+H), "Ptr")
                , OBM := DllCall("SelectObject", "Ptr", PDC, "Ptr", HBM, "Ptr")
                , DllCall("PrintWindow", "Ptr", hWnd, "Ptr", PDC, "UInt", (mode=2?2:0)|!!onlyClientArea)
                if scale != 1 || X != 0 || Y != 0 {
                    PDC2 := DllCall("CreateCompatibleDC", "Ptr", PDC, "Ptr")
                    , HBM2 := DllCall("CreateCompatibleBitmap", "Ptr", PDC, "Int", Max(40,sW), "Int", Max(40,sH), "Ptr")
                    , OBM2 := DllCall("SelectObject", "Ptr", PDC2, "Ptr", HBM2, "Ptr")
                    , PrevStretchBltMode := DllCall("SetStretchBltMode", "Ptr", PDC, "Int", 3, "Int") ; COLORONCOLOR
                    , DllCall("StretchBlt", "Ptr", PDC2, "Int", 0, "Int", 0, "Int", sW, "Int", sH, "Ptr", PDC, "Int", X, "Int", Y, "Int", W, "Int", H, "UInt", 0x00CC0020 | this.CAPTUREBLT) ; SRCCOPY
                    , DllCall("SetStretchBltMode", "Ptr", PDC, "Int", PrevStretchBltMode)
                    , DllCall("SelectObject", "Ptr", PDC2, "Ptr", obm2)
                    , DllCall("DeleteDC", "Ptr", PDC)
                    , DllCall("DeleteObject", "UPtr", HBM)
                    , hbm := hbm2, pdc := pdc2
                }
                DllCall("SelectObject", "Ptr", PDC, "Ptr", OBM)
                , DllCall("DeleteDC", "Ptr", HDC)
                , oHBM := this.IBase(HBM), oHBM.DC := PDC
                return oHBM.DefineProp("__Delete", {call:(this, *)=>(DllCall("DeleteObject", "Ptr", this), DllCall("DeleteDC", "Ptr", this.DC))})
            }
        } else {
            HDC := DllCall("GetDC", "Ptr", 0, "Ptr")
        }
        PDC := DllCall("CreateCompatibleDC", "Ptr", HDC, "Ptr")
        , HBM := DllCall("CreateCompatibleBitmap", "Ptr", HDC, "Int", Max(40,sW), "Int", Max(40,sH), "Ptr")
        , OBM := DllCall("SelectObject", "Ptr", PDC, "Ptr", HBM, "Ptr")
        if sW < 40 || sH < 40 ; Fills the bitmap so it's at least 40x40, which seems to improve recognition
            DllCall("StretchBlt", "Ptr", PDC, "Int", 0, "Int", 0, "Int", Max(40,sW), "Int", Max(40,sH), "Ptr", HDC, "Int", X, "Int", Y, "Int", 1, "Int", 1, "UInt", 0x00CC0020 | this.CAPTUREBLT) ; SRCCOPY. 
        PrevStretchBltMode := DllCall("SetStretchBltMode", "Ptr", PDC, "Int", 3, "Int") ; COLORONCOLOR
        , DllCall("StretchBlt", "Ptr", PDC, "Int", 0, "Int", 0, "Int", sW, "Int", sH, "Ptr", HDC, "Int", X, "Int", Y, "Int", W, "Int", H, "UInt", 0x00CC0020 | this.CAPTUREBLT) ; SRCCOPY
        , DllCall("SetStretchBltMode", "Ptr", PDC, "Int", PrevStretchBltMode)
        , DllCall("SelectObject", "Ptr", PDC, "Ptr", OBM)
        , DllCall("DeleteDC", "Ptr", HDC)
        , oHBM := this.IBase(HBM), oHBM.DC := PDC
        return oHBM.DefineProp("__Delete", {call:(this, *)=>(DllCall("DeleteObject", "Ptr", this), DllCall("DeleteDC", "Ptr", this.DC))})
    }

    static CreateDirect3DSoftwareBitmapFromWindow(hWnd) {
        static init := 0, DXGIDevice, Direct3DDevice, Direct3D11CaptureFramePoolStatics, GraphicsCaptureItemInterop, GraphicsCaptureItemGUID, D3D_Device, D3D_Context
        local x, y, w, h, rect
        if !init {
            DllCall("LoadLibrary","str","DXGI")
            DllCall("LoadLibrary","str","D3D11")
            DllCall("LoadLibrary","str","Dwmapi")
            DllCall("D3D11\D3D11CreateDevice", "ptr", 0, "int", D3D_DRIVER_TYPE_HARDWARE := 1, "ptr", 0, "uint", D3D11_CREATE_DEVICE_BGRA_SUPPORT := 0x20, "ptr", 0, "uint", 0, "uint", D3D11_SDK_VERSION := 7, "ptr*", D3D_Device:=ComValue(13, 0), "ptr*", 0, "ptr*", D3D_Context:=ComValue(13, 0))
            DXGIDevice := ComObjQuery(D3D_Device, IID_IDXGIDevice := "{54ec77fa-1377-44e6-8c32-88fd5f44c84c}")
            DllCall("D3D11\CreateDirect3D11DeviceFromDXGIDevice", "ptr", DXGIDevice, "ptr*", GraphicsDevice:=ComValue(13, 0))
            Direct3DDevice := ComObjQuery(GraphicsDevice, IDirect3DDevice := "{A37624AB-8D5F-4650-9D3E-9EAE3D9BC670}")
            Direct3D11CaptureFramePoolStatics := this.CreateClass("Windows.Graphics.Capture.Direct3D11CaptureFramePool", IDirect3D11CaptureFramePoolStatics := "{7784056a-67aa-4d53-ae54-1088d5a8ca21}")
            GraphicsCaptureItemStatics := this.CreateClass("Windows.Graphics.Capture.GraphicsCaptureItem", IGraphicsCaptureItemStatics := "{A87EBEA5-457C-5788-AB47-0CF1D3637E74}")
            GraphicsCaptureItemInterop := ComObjQuery(GraphicsCaptureItemStatics, IGraphicsCaptureItemInterop := "{3628E81B-3CAC-4C60-B7F4-23CE0E0C3356}")
            GraphicsCaptureItemGUID := Buffer(16,0)
            DllCall("ole32\CLSIDFromString", "wstr", IGraphicsCaptureItem := "{79c3f95b-31f7-4ec2-a464-632ef5d30760}", "ptr", GraphicsCaptureItemGUID)
            init := 1
        }
        ; INIT done

        DllCall("Dwmapi.dll\DwmGetWindowAttribute", "ptr", hWnd, "uint", DWMWA_EXTENDED_FRAME_BOUNDS := 9, "ptr", rect := Buffer(16,0), "uint", 16)
        x := NumGet(rect, 0, "int"), y := NumGet(rect, 4, "int"), w := NumGet(rect, 8, "int") - x, h := NumGet(rect, 12, "int") - y
        ComCall(6, Direct3D11CaptureFramePoolStatics, "ptr", Direct3DDevice, "int", B8G8R8A8UIntNormalized := 87, "int", numberOfBuffers := 2, "int64", (h << 32) | w, "ptr*", Direct3D11CaptureFramePool:=ComValue(13, 0))   ; Direct3D11CaptureFramePool.Create
        if ComCall(3, GraphicsCaptureItemInterop, "ptr", hWnd, "ptr", GraphicsCaptureItemGUID, "ptr*", GraphicsCaptureItem:=ComValue(13, 0), "uint") {   ; IGraphicsCaptureItemInterop::CreateForWindow
            this.CloseIClosable(Direct3D11CaptureFramePool)
            throw Error("Failed to capture GraphicsItem of window",, -1)
        }
        ComCall(10, Direct3D11CaptureFramePool, "ptr", GraphicsCaptureItem, "ptr*", GraphicsCaptureSession:=ComValue(13, 0))   ; Direct3D11CaptureFramePool.CreateCaptureSession

        GraphicsCaptureSession2 := ComObjQuery(GraphicsCaptureSession, IGraphicsCaptureSession2 := "{2c39ae40-7d2e-5044-804e-8b6799d4cf9e}")
        ComCall(7, GraphicsCaptureSession2, "int", 0)   ; GraphicsCaptureSession.IsCursorCaptureEnabled put

        if (Integer(StrSplit(A_OSVersion, ".")[3]) >= 20348) { ; hide border
            GraphicsCaptureSession3 := ComObjQuery(GraphicsCaptureSession, IGraphicsCaptureSession3 := "{f2cdd966-22ae-5ea1-9596-3a289344c3be}")
            ComCall(7, GraphicsCaptureSession3, "int", 0)   ; GraphicsCaptureSession.IsBorderRequired put
        }
        ComCall(6, GraphicsCaptureSession)   ; GraphicsCaptureSession.StartCapture
        Loop {
            ComCall(7, Direct3D11CaptureFramePool, "ptr*", Direct3D11CaptureFrame:=ComValue(13, 0))   ; Direct3D11CaptureFramePool.TryGetNextFrame
            if (Direct3D11CaptureFrame.ptr != 0)
                break
        }
        ComCall(6, Direct3D11CaptureFrame, "ptr*", Direct3DSurface:=ComValue(13, 0))   ; Direct3D11CaptureFrame.Surface

        ComCall(11, this.SoftwareBitmapStatics, "ptr", Direct3DSurface, "ptr*", SoftwareBitmap:=ComValue(13, 0)) ; SoftwareBitmap::CreateCopyFromSurfaceAsync
        this.WaitForAsync(&SoftwareBitmap)

        this.CloseIClosable(Direct3D11CaptureFramePool)
        this.CloseIClosable(GraphicsCaptureSession)
        if GraphicsCaptureSession2 {
            this.CloseIClosable(GraphicsCaptureSession2)
        }
        if IsSet(GraphicsCaptureSession3) {
            this.CloseIClosable(GraphicsCaptureSession3)
        }
        this.CloseIClosable(Direct3D11CaptureFrame)
        this.CloseIClosable(Direct3DSurface)

        SoftwareBitmap.x := x, SoftwareBitmap.y := y, SoftwareBitmap.w := w, SoftwareBitmap.h := h
        return SoftwareBitmap
    }

    static HBitmapToRandomAccessStream(hBitmap) {
        static PICTYPE_BITMAP := 1
             , BSOS_DEFAULT   := 0
             , sz := 8 + A_PtrSize*2
        local PICTDESC, riid, size, pIRandomAccessStream
             
        DllCall("Ole32\CreateStreamOnHGlobal", "Ptr", 0, "UInt", true, "Ptr*", pIStream:=ComValue(13,0), "UInt")
        , PICTDESC := Buffer(sz, 0)
        , NumPut("uint", sz, "uint", PICTYPE_BITMAP, "ptr", IsInteger(hBitmap) ? hBitmap : hBitmap.ptr, PICTDESC)
        , riid := this.CLSIDFromString(this.IID_IPicture)
        , DllCall("OleAut32\OleCreatePictureIndirect", "Ptr", PICTDESC, "Ptr", riid, "UInt", 0, "Ptr*", pIPicture:=ComValue(13,0), "UInt")
        , ComCall(15, pIPicture, "Ptr", pIStream, "UInt", true, "uint*", &size:=0, "UInt") ; IPicture::SaveAsFile
        , riid := this.CLSIDFromString(this.IID_IRandomAccessStream)
        , DllCall("ShCore\CreateRandomAccessStreamOverStream", "Ptr", pIStream, "UInt", BSOS_DEFAULT, "Ptr", riid, "Ptr*", pIRandomAccessStream:=ComValue(13, 0), "UInt")
        Return pIRandomAccessStream
    }

    ; Converts HBITMAP to SoftwareBitmap. NOTE: SetStretchBltMode HALFTONE breaks this
    ; The optional transform parameter may contain {grayscale, invertcolors}
    static HBitmapToSoftwareBitmap(hBitmap, hDC?, transform?) {
        local bi := Buffer(40, 0), W, H, BitmapBuffer, MemoryBuffer, MemoryBufferReference, BufferByteAccess, BufferSize
        hDC := (hBitmap is OCR.IBase ? hBitmap.DC : (hDC ?? dhDC := DllCall("GetDC", "Ptr", 0, "UPtr")))

        NumPut("uint", 40, bi, 0)
        DllCall("GetDIBits", "ptr", hDC, "ptr", hBitmap, "uint", 0, "uint", 0, "ptr", 0, "ptr", bi, "uint", 0)
        W := NumGet(bi, 4, "int"), H := NumGet(bi, 8, "int")

        ComCall(7, this.SoftwareBitmapFactory, "int", 87, "int", W, "int", H, "int", 0, "ptr*", SoftwareBitmap := ComValue(13,0)) ; CreateWithAlpha: Bgra8 & Premultiplied
        ComCall(15, SoftwareBitmap, "int", 2, "ptr*", &BitmapBuffer := 0) ; LockBuffer
        MemoryBuffer := ComObjQuery(BitmapBuffer, "{fbc4dd2a-245b-11e4-af98-689423260cf8}")
        ComCall(6, MemoryBuffer, "ptr*", &MemoryBufferReference := 0) ; CreateReference
        BufferByteAccess := ComObjQuery(MemoryBufferReference, "{5b0d3235-4dba-4d44-865e-8f1d0e4fd04d}")
        ComCall(3, BufferByteAccess, "ptr*", &SoftwareBitmapByteBuffer:=0, "uint*", &BufferSize:=0) ; GetBuffer

        NumPut("short", 32, "short", 0, bi, 14), NumPut("int", -H, bi, 8) ; Negative height to get correctly oriented image
        DllCall("GetDIBits", "ptr", hDC, "ptr", hBitmap, "uint", 0, "uint", H, "ptr", SoftwareBitmapByteBuffer, "ptr", bi, "uint", 0)
        if IsSet(transform) {
            if (transform.HasProp("grayscale") && transform.grayscale)
                DllCall(this.GrayScaleMCode, "ptr", SoftwareBitmapByteBuffer, "uint", w, "uint", h, "uint", (w*4+3) // 4 * 4, "cdecl uint")
            if (transform.HasProp("monochrome") && transform.monochrome)
                DllCall(this.MonochromeMCode, "ptr", SoftwareBitmapByteBuffer, "uint", w, "uint", h, "uint", (w*4+3) // 4 * 4, "uint", transform.monochrome, "cdecl uint")
            if (transform.HasProp("invertcolors") && transform.invertcolors)
                DllCall(this.InvertColorsMCode, "ptr", SoftwareBitmapByteBuffer, "uint", w, "uint", h, "uint", (w*4+3) // 4 * 4, "cdecl uint")
        }
        
        if IsSet(dhDC)
            DllCall("DeleteDC", "ptr", dhDC)
        if BufferByteAccess.HasMethod("Dispose")
            BufferByteAccess.Dispose()
        if MemoryBuffer.HasMethod("Dispose")
            MemoryBuffer.Dispose()
        BufferByteAccess := "", ObjRelease(MemoryBufferReference), MemoryBuffer := "", ObjRelease(BitmapBuffer) ; Release in correct order

        return SoftwareBitmap
    }

    static MCode(mcode) {
        static e := Map('1', 4, '2', 1), c := (A_PtrSize=8) ? "x64" : "x86"
        if (!regexmatch(mcode, "^([0-9]+),(" c ":|.*?," c ":)([^,]+)", &m))
          return
        if (!DllCall("crypt32\CryptStringToBinary", "str", m.3, "uint", 0, "uint", e[m.1], "ptr", 0, "uint*", &s := 0, "ptr", 0, "ptr", 0))
          return
        p := DllCall("GlobalAlloc", "uint", 0, "ptr", s, "ptr")
        if (c="x64")
          DllCall("VirtualProtect", "ptr", p, "ptr", s, "uint", 0x40, "uint*", &op := 0)
        if (DllCall("crypt32\CryptStringToBinary", "str", m.3, "uint", 0, "uint", e[m.1], "ptr", p, "uint*", &s, "ptr", 0, "ptr", 0))
          return p
        DllCall("GlobalFree", "ptr", p)
      }

    static DisplayHBitmap(hBitmap) {
        local gImage := Gui("-DPIScale"), W, H
        , hPic := gImage.Add("Text", "0xE w640 h640")
        SendMessage(0x172, 0, hBitmap,, hPic.hWnd)
        hPic.GetPos(,,&W, &H)
        gImage.Show("w" (W+20) " H" (H+20))
        WinWaitClose gImage
    }

    static SoftwareBitmapToRandomAccessStream(SoftwareBitmap) {
        InMemoryRandomAccessStream := this.CreateClass("Windows.Storage.Streams.InMemoryRandomAccessStream")
        ComCall(8, this.BitmapEncoderStatics, "ptr", encoderId := Buffer(16, 0)) ; IBitmapEncoderStatics::PngEncoderId
        ComCall(13, this.BitmapEncoderStatics, "ptr", encoderId, "ptr", InMemoryRandomAccessStream, "ptr*", BitmapEncoder:=ComValue(13,0)) ; IBitmapEncoderStatics::CreateAsync
        this.WaitForAsync(&BitmapEncoder)
        BitmapEncoderWithSoftwareBitmap := ComObjQuery(BitmapEncoder, "{686cd241-4330-4c77-ace4-0334968b1768}")
        ComCall(6, BitmapEncoderWithSoftwareBitmap, "ptr", SoftwareBitmap) ; SetSoftwareBitmap
        ComCall(19, BitmapEncoder, "ptr*", asyncAction:=ComValue(13,0)) ; FlushAsync
        this.WaitForAsync(&asyncAction)
        ComCall(11, InMemoryRandomAccessStream, "int64", 0) ; Seek to beginning
        return InMemoryRandomAccessStream
    }

    static CreateClass(str, interface?) {
        local hString := this.CreateHString(str), result
        if !IsSet(interface) {
            result := DllCall("Combase.dll\RoActivateInstance", "ptr", hString, "ptr*", cls:=ComValue(13, 0), "uint")
        } else {
            GUID := this.CLSIDFromString(interface)
            result := DllCall("Combase.dll\RoGetActivationFactory", "ptr", hString, "ptr", GUID, "ptr*", cls:=ComValue(13, 0), "uint")
        }
        if (result != 0) {
            if (result = 0x80004002)
                throw Error("No such interface supported", -1, interface)
            else if (result = 0x80040154)
                throw Error("Class not registered", -1)
            else
                throw Error(result)
        }
        this.DeleteHString(hString)
        return cls
    }
    
    static CreateHString(str) => (DllCall("Combase.dll\WindowsCreateString", "wstr", str, "uint", StrLen(str), "ptr*", &hString:=0), hString)
    
    static DeleteHString(hString) => DllCall("Combase.dll\WindowsDeleteString", "ptr", hString)
    
    static WaitForAsync(&obj) {
        local AsyncInfo := ComObjQuery(obj, this.IID_IAsyncInfo), status, ErrorCode
        Loop {
            ComCall(7, AsyncInfo, "uint*", &status:=0)   ; IAsyncInfo.Status
            if (status != 0) {
                if (status != 1) {
                    ComCall(8, ASyncInfo, "uint*", &ErrorCode:=0)   ; IAsyncInfo.ErrorCode
                    throw Error("AsyncInfo failed with status error " ErrorCode, -1)
                }
                break
            }
            Sleep this.PerformanceMode ? -1 : 0
        }
        ComCall(8, obj, "ptr*", ObjectResult:=this.IBase())   ; GetResults
        obj := ObjectResult
    }

    static CloseIClosable(pClosable) {
        static IClosable := "{30D5A829-7FA4-4026-83BB-D75BAE4EA99E}"
        local Close := ComObjQuery(pClosable, IClosable)
        ComCall(6, Close)   ; Close
    }

    static CLSIDFromString(IID) {
        local CLSID := Buffer(16), res
        if res := DllCall("ole32\CLSIDFromString", "WStr", IID, "Ptr", CLSID, "UInt")
           throw Error("CLSIDFromString failed. Error: " . Format("{:#x}", res))
        Return CLSID
    }

    static NormalizeCoordinates(result, scale, x:=0, y:=0) {
        local word
        if (scale == 1 && x == 0 && y == 0)
            return result
        for word in result.Words
            word.x := Integer(word.x / scale)+x, word.y := Integer(word.y / scale)+y, word.w := Integer(word.w / scale), word.h := Integer(word.h / scale), word.BoundingRect := {X:word.x, Y:word.y, W:word.w, H:word.h}
        return result
    }
    
    static __OpenPdfDocument(IRandomAccessStream, Password:="") {
        PdfDocumentStatics := this.CreateClass("Windows.Data.Pdf.PdfDocument", this.IID_IPdfDocumentStatics)
        ComCall(8, PdfDocumentStatics, "ptr", IRandomAccessStream, "ptr*", PdfDocument:=ComValue(13, 0)) ; LoadFromStreamAsync
        this.WaitForAsync(&PdfDocument)
        return PdfDocument
    }

    static __ExtractNamedParameters(obj, params*) {
        local i := 0
        if !IsObject(obj) || Type(obj) != "Object"
            return 0
        Loop params.Length // 2 {
            name := params[++i], value := params[++i]
            if obj.HasProp(name)
                %value% := obj.%name%
        }
        return 1
    }

    static __ExtractTransformParameters(obj, &transform) {
        local scale := 1, grayscale := 0, invertcolors := 0, monochrome := 0, rotate := 0, flip := 0
        if IsObject(obj)
            this.__ExtractNamedParameters(obj, "scale", &scale, "grayscale", &grayscale, "invertcolors", &invertcolors, "monochrome", &monochrome, "rotate", &rotate, "flip", &flip, "transform", &transform)

        if IsSet(transform) && IsObject(transform) {
            for prop in ["scale", "grayscale", "invertcolors", "monochrome", "rotate", "flip"]
                if !transform.HasProp(prop)
                    transform.%prop% := %prop%
        } else
            transform := {scale:scale, grayscale:grayscale, invertcolors:invertcolors, monochrome:monochrome, rotate:rotate, flip:flip}
    
        transform.flip := transform.flip = "y" ? 1 : transform.flip = "x" ? 2 : transform.flip
    }

    static __DeleteProps(obj, props*) {
        if IsObject(obj)
            for prop in props
                obj.DeleteProp(prop)
    }

    /**
     * Converts coordinates between screen, window and client.
     * @param X X-coordinate to convert
     * @param Y Y-coordinate to convert
     * @param outX Variable where to store the converted X-coordinate
     * @param outY Variable where to store the converted Y-coordinate
     * @param relativeFrom CoordMode where to convert from. Default is A_CoordModeMouse.
     * @param relativeTo CoordMode where to convert to. Default is Screen.
     * @param winTitle A window title or other criteria identifying the target window. 
     * @param winText If present, this parameter must be a substring from a single text element of the target window.
     * @param excludeTitle Windows whose titles include this value will not be considered.
     * @param excludeText Windows whose text include this value will not be considered.
     */
    static ConvertWinPos(X, Y, &outX, &outY, relativeFrom:="", relativeTo:="screen", winTitle?, winText?, excludeTitle?, excludeText?) {
        relativeFrom := relativeFrom || A_CoordModeMouse
        if relativeFrom = relativeTo {
            outX := X, outY := Y
            return
        }
        local hWnd := WinExist(winTitle?, winText?, excludeTitle?, excludeText?)

        switch relativeFrom, 0 {
            case "screen", "s":
                if relativeTo = "window" || relativeTo = "w" {
                    DllCall("user32\GetWindowRect", "Int", hWnd, "Ptr", RECT := Buffer(16))
                    outX := X-NumGet(RECT, 0, "Int"), outY := Y-NumGet(RECT, 4, "Int")
                } else { 
                    ; screen to client
                    pt := Buffer(8), NumPut("int",X,pt), NumPut("int",Y,pt,4)
                    DllCall("ScreenToClient", "Int", hWnd, "Ptr", pt)
                    outX := NumGet(pt,0,"int"), outY := NumGet(pt,4,"int")
                }
            case "window", "w":
                ; window to screen
                WinGetPos(&outX, &outY,,,hWnd)
                outX += X, outY += Y
                if relativeTo = "client" || relativeTo = "c" {
                    ; screen to client
                    pt := Buffer(8), NumPut("int",outX,pt), NumPut("int",outY,pt,4)
                    DllCall("ScreenToClient", "Int", hWnd, "Ptr", pt)
                    outX := NumGet(pt,0,"int"), outY := NumGet(pt,4,"int")
                }
            case "client", "c":
                ; client to screen
                pt := Buffer(8), NumPut("int",X,pt), NumPut("int",Y,pt,4)
                DllCall("ClientToScreen", "Int", hWnd, "Ptr", pt)
                outX := NumGet(pt,0,"int"), outY := NumGet(pt,4,"int")
                if relativeTo = "window" || relativeTo = "w" { ; screen to window
                    DllCall("user32\GetWindowRect", "Int", hWnd, "Ptr", RECT := Buffer(16))
                    outX -= NumGet(RECT, 0, "Int"), outY -= NumGet(RECT, 4, "Int")
                }
        }
    }
}
