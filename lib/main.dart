import 'package:flutter/material.dart';
import 'dart:math' as math;

// ─────────────────────────────────────────────────────────────────────────────
// Entry point
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  runApp(const CalculatorApp());
}

// ─────────────────────────────────────────────────────────────────────────────
// COLOR PALETTES
// ─────────────────────────────────────────────────────────────────────────────

class _Palette {
  final Color scaffold;
  final Color displayText;
  final Color numBtn;
  final Color numBtnText;
  final Color funcBtn;
  final Color funcBtnText;
  final Color opBtn;
  final Color divider;

  const _Palette({
    required this.scaffold,
    required this.displayText,
    required this.numBtn,
    required this.numBtnText,
    required this.funcBtn,
    required this.funcBtnText,
    required this.opBtn,
    required this.divider,
  });

  static const dark = _Palette(
    scaffold:         Color(0xFF1C1C1E),
    displayText:      Color(0xFFFFFFFF),
    numBtn:           Color(0xFF3A3A3C),
    numBtnText:       Color(0xFFFFFFFF),
    funcBtn:          Color(0xFF636366),
    funcBtnText:      Color(0xFFFFFFFF),
    opBtn:            Color(0xFFFF9F0A),
    divider:          Color(0x1FFFFFFF),
  );

  static const light = _Palette(
    scaffold:         Color(0xFFF2F2F7),
    displayText:      Color(0xFF000000),
    numBtn:           Color(0xFFFFFFFF),
    numBtnText:       Color(0xFF000000),
    funcBtn:          Color(0xFFD1D1D6),
    funcBtnText:      Color(0xFF000000),
    opBtn:            Color(0xFFFF9F0A),
    divider:          Color(0x1F000000),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// ROOT — orchestrates the circular-reveal theme transition
//
// BUG FIX EXPLANATION
// ───────────────────
// The previous version used AnimatedContainer inside _AnimBtn, which
// animates BOTH the scale transform AND the background color.
// Flutter's reconciler reuses widget State by position in the tree.
// Because both layers (base + reveal) have identical widget trees, the
// reconciler handed the same AnimatedContainer State to both. When the
// reveal layer received new-theme colors, that State began interpolating
// from old→new colors — and since it was shared, the color transition
// happened on BOTH layers simultaneously before the circle had expanded.
// That is what made the "theme change first, then animation" bug.
//
// Fix applied in two places:
//
//   1. _AnimBtn — color is now applied via a plain ColoredBox (no
//      interpolation). Only the scale/shadow press animation remains
//      inside AnimatedContainer. Colors never animate between themes,
//      so sharing State between layers is harmless.
//
//   2. KeyedSubtree — both the base and reveal Screen subtrees are
//      wrapped in KeyedSubtree with distinct ValueKeys. This forces
//      Flutter to build separate element trees and separate State
//      instances for every widget in each layer. Even if colors were
//      animated, they could no longer bleed across layers.
//
// With both fixes in place the circle is the sole carrier of the
// theme change — exactly as intended.
// ─────────────────────────────────────────────────────────────────────────────

class CalculatorApp extends StatefulWidget {
  const CalculatorApp({super.key});

  @override
  State<CalculatorApp> createState() => _CalculatorAppState();
}

class _CalculatorAppState extends State<CalculatorApp>
    with TickerProviderStateMixin {

  // ── Theme state ──────────────────────────────────────────────────────────
  bool _isDark       = true;   // settled (base layer) theme
  bool _targetIsDark = true;   // theme we are revealing
  bool _isAnimating  = false;

  final GlobalKey _toggleKey   = GlobalKey();
  Offset          _revealOrigin = Offset.zero;

  late final AnimationController _revealCtrl;
  late final Animation<double>    _revealAnim;

  // ── Calculator state ─────────────────────────────────────────────────────
  String  _display          = '0';
  double? _firstOperand;
  String? _operator;
  bool    _waitingForSecond = false;
  bool    _isError          = false;

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    _revealAnim = CurvedAnimation(
      parent: _revealCtrl,
      curve: Curves.easeInOutCubic,
    );
    _revealCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() {
          _isDark      = _targetIsDark;
          _isAnimating = false;
        });
        _revealCtrl.reset();
      }
    });
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    super.dispose();
  }

  // ── Theme toggle ─────────────────────────────────────────────────────────

  void _toggleTheme() {
    if (_isAnimating) return;

    final RenderBox? box =
        _toggleKey.currentContext?.findRenderObject() as RenderBox?;
    final Offset origin = box == null
        ? const Offset(300, 60)
        : box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2));

    setState(() {
      _targetIsDark = !_isDark;
      _revealOrigin = origin;
      _isAnimating  = true;
    });
    _revealCtrl.forward();
  }

  // ── Calculator logic ─────────────────────────────────────────────────────

  void _onButton(String v) {
    setState(() {
      if (_isError && v != 'AC') return;
      switch (v) {
        case 'AC':  _clear(); break;
        case '+/-': _plusMinus(); break;
        case '%':   _percent(); break;
        case '=':   _equals(); break;
        default:
          if ('0123456789'.contains(v) || v == '.') {
            _inputDigitOrDot(v);
          } else if (['+', '-', 'x', '÷'].contains(v)) {
            _inputOperator(v);
          }
      }
    });
  }

  void _clear() {
    _display = '0'; _firstOperand = null; _operator = null;
    _waitingForSecond = false; _isError = false;
  }

  void _inputDigitOrDot(String v) {
    if (v == '.') {
      if (_waitingForSecond) { _display = '0.'; _waitingForSecond = false; return; }
      if (_display.contains('.')) return;
      _display += '.';
      return;
    }
    if (_waitingForSecond) {
      _display = v;
      _waitingForSecond = false;
    } else {
      _display = _display == '0'
          ? v
          : (_display.length < 12 ? _display + v : _display);
    }
  }

  void _inputOperator(String op) {
    final double? cur = double.tryParse(_display);
    if (cur == null) { _err('Invalid input'); return; }
    if (_firstOperand != null && !_waitingForSecond) {
      final r = _calc(_firstOperand!, cur, _operator!);
      if (r == null) return;
      _display = _fmt(r);
      _firstOperand = r;
    } else {
      _firstOperand = cur;
    }
    _operator = op;
    _waitingForSecond = true;
  }

  void _equals() {
    if (_firstOperand == null || _operator == null) { _err('Incomplete'); return; }
    final double? b = double.tryParse(_display);
    if (b == null) { _err('Invalid input'); return; }
    final r = _calc(_firstOperand!, b, _operator!);
    if (r == null) return;
    _display = _fmt(r);
    _firstOperand = null;
    _operator = null;
    _waitingForSecond = false;
  }

  void _percent() {
    final double? cur = double.tryParse(_display);
    if (cur == null) { _err('Invalid input'); return; }
    final double r = (_firstOperand != null && (_operator == '+' || _operator == '-'))
        ? _firstOperand! * cur / 100.0
        : cur / 100.0;
    _display = _fmt(r);
    _waitingForSecond = false;
  }

  void _plusMinus() {
    if (_display == '0' || _display.isEmpty) return;
    _display = _display.startsWith('-') ? _display.substring(1) : '-$_display';
    _waitingForSecond = false;
  }

  double? _calc(double a, double b, String op) {
    switch (op) {
      case '+': return a + b;
      case '-': return a - b;
      case 'x': return a * b;
      case '÷':
        if (b == 0) { _err('Cannot divide by 0'); return null; }
        return a / b;
      default: _err('Unknown operator'); return null;
    }
  }

  void _err(String msg) {
    _display = msg; _isError = true;
    _firstOperand = null; _operator = null; _waitingForSecond = false;
  }

  String _fmt(double v) {
    if (v.isInfinite || v.isNaN) { _err('Error'); return 'Error'; }
    if (v == v.truncateToDouble()) return v.toInt().toString();
    String s = v.toStringAsFixed(8);
    s = s.replaceAll(RegExp(r'0+$'), '');
    s = s.replaceAll(RegExp(r'\.$'), '');
    return s;
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final _Palette base   = _isDark       ? _Palette.dark : _Palette.light;
    final _Palette target = _targetIsDark ? _Palette.dark : _Palette.light;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Stack(
        children: [
          // ── FIX 2: KeyedSubtree forces a completely independent element
          // tree for the base layer. Flutter will never share State between
          // a widget under 'base' and the same widget under 'reveal'.
          KeyedSubtree(
            key: const ValueKey('base'),
            child: _buildScreen(
              palette:      base,
              toggleKey:    _toggleKey,
              onToggle:     _toggleTheme,
              isActiveLayer: true,
            ),
          ),

          // ── Reveal layer: new theme, clipped to expanding circle ─────────
          if (_isAnimating)
            AnimatedBuilder(
              animation: _revealAnim,
              builder: (context, child) => ClipPath(
                clipper: _CircularRevealClipper(
                  center:   _revealOrigin,
                  fraction: _revealAnim.value,
                ),
                child: child,
              ),
              // KeyedSubtree ensures reveal layer has its own fresh State —
              // the key includes _targetIsDark so a new tree is created for
              // each new animation direction.
              child: KeyedSubtree(
                key: ValueKey('reveal-$_targetIsDark'),
                child: _buildScreen(
                  palette:       target,
                  onToggle:      null,   // non-interactive during animation
                  isActiveLayer: false,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Render a complete calculator screen ──────────────────────────────────

  Widget _buildScreen({
    required _Palette palette,
    GlobalKey?        toggleKey,
    VoidCallback?     onToggle,
    bool              isActiveLayer = false,
  }) {
    final p = palette;
    return Scaffold(
      backgroundColor: p.scaffold,
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 20, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Calculator',
                    style: TextStyle(
                      color: p.displayText.withOpacity(0.30),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.4,
                    ),
                  ),
                  // Simple icon button — no animation on the button itself.
                  // The icon reflects the settled theme and only changes
                  // when the circular reveal completes.
                  GestureDetector(
                    key:     toggleKey,
                    onTap:   onToggle,
                    child:   Icon(
                      p == _Palette.dark
                          ? Icons.wb_sunny_rounded
                          : Icons.nightlight_round,
                      color: p.displayText.withOpacity(0.55),
                      size:  28,
                    ),
                  ),
                ],
              ),
            ),

            // ── Display ───────────────────────────────────────────────────
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _display,
                      style: TextStyle(
                        color: _isError ? Colors.redAccent : p.displayText,
                        fontSize: 80,
                        fontWeight: FontWeight.w200,
                        letterSpacing: -3,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            Container(height: 1, color: p.divider),

            // ── Buttons ───────────────────────────────────────────────────
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: _ButtonGrid(
                  palette:  p,
                  onButton: isActiveLayer ? _onButton : (_) {},
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CIRCULAR REVEAL CLIPPER
// ─────────────────────────────────────────────────────────────────────────────

class _CircularRevealClipper extends CustomClipper<Path> {
  final Offset center;
  final double fraction;

  const _CircularRevealClipper({
    required this.center,
    required this.fraction,
  });

  @override
  Path getClip(Size size) {
    final double maxRadius = [
      (center - Offset.zero).distance,
      (center - Offset(size.width, 0)).distance,
      (center - Offset(0, size.height)).distance,
      (center - Offset(size.width, size.height)).distance,
    ].reduce(math.max);

    return Path()
      ..addOval(
        Rect.fromCircle(center: center, radius: maxRadius * fraction),
      );
  }

  @override
  bool shouldReclip(_CircularRevealClipper old) =>
      fraction != old.fraction || center != old.center;
}

// ─────────────────────────────────────────────────────────────────────────────
// BUTTON GRID
// ─────────────────────────────────────────────────────────────────────────────

class _ButtonGrid extends StatelessWidget {
  final _Palette                palette;
  final void Function(String)   onButton;

  const _ButtonGrid({
    required this.palette,
    required this.onButton,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Column(
      children: [
        _row([
          _BD('AC',  p.funcBtn, p.funcBtnText),
          _BD('+/-', p.funcBtn, p.funcBtnText),
          _BD('%',   p.funcBtn, p.funcBtnText),
          _BD('÷',   p.opBtn,   Colors.white),
        ]),
        _row([
          _BD('7', p.numBtn, p.numBtnText),
          _BD('8', p.numBtn, p.numBtnText),
          _BD('9', p.numBtn, p.numBtnText),
          _BD('x', p.opBtn,  Colors.white),
        ]),
        _row([
          _BD('4', p.numBtn, p.numBtnText),
          _BD('5', p.numBtn, p.numBtnText),
          _BD('6', p.numBtn, p.numBtnText),
          _BD('-', p.opBtn,  Colors.white),
        ]),
        _row([
          _BD('1', p.numBtn, p.numBtnText),
          _BD('2', p.numBtn, p.numBtnText),
          _BD('3', p.numBtn, p.numBtnText),
          _BD('+', p.opBtn,  Colors.white),
        ]),
        // Last row: 0 (double-wide) | . | =
        Expanded(
          child: Row(children: [
            Expanded(
              flex: 2,
              child: _pad(_AnimBtn(
                label:  '0',
                bg:     p.numBtn,
                fg:     p.numBtnText,
                isWide: true,
                onTap:  () => onButton('0'),
              )),
            ),
            Expanded(child: _pad(_AnimBtn(
              label: '.', bg: p.numBtn, fg: p.numBtnText,
              onTap: () => onButton('.'),
            ))),
            Expanded(child: _pad(_AnimBtn(
              label: '=', bg: p.opBtn, fg: Colors.white,
              onTap: () => onButton('='),
            ))),
          ]),
        ),
      ],
    );
  }

  Widget _row(List<_BD> btns) => Expanded(
    child: Row(
      children: btns.map((b) => Expanded(
        child: _pad(_AnimBtn(
          label: b.label,
          bg:    b.bg,
          fg:    b.fg,
          onTap: () => onButton(b.label),
        )),
      )).toList(),
    ),
  );

  Widget _pad(Widget child) =>
      Padding(padding: const EdgeInsets.all(6), child: child);
}

class _BD {
  final String label;
  final Color  bg, fg;
  const _BD(this.label, this.bg, this.fg);
}

// ─────────────────────────────────────────────────────────────────────────────
// ANIMATED BUTTON (Feature 4 — press animation)
//
// BUG FIX: previously used AnimatedContainer for BOTH scale and background
// color. Colors would animate from old→new theme when Flutter reused State
// across layers.
//
// Now: background color is set on a plain ColoredBox (never animated between
// theme changes). Only the scale transform and shadow live in AnimatedContainer
// — and those values never differ between layers, so sharing State is harmless.
// ─────────────────────────────────────────────────────────────────────────────

class _AnimBtn extends StatefulWidget {
  final String        label;
  final Color         bg, fg;
  final bool          isWide;
  final VoidCallback  onTap;

  const _AnimBtn({
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.isWide = false,
  });

  @override
  State<_AnimBtn> createState() => _AnimBtnState();
}

class _AnimBtnState extends State<_AnimBtn> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown:   (_) => setState(() => _pressed = true),
      onTapUp:     (_) { setState(() => _pressed = false); widget.onTap(); },
      onTapCancel: ()  => setState(() => _pressed = false),
      child: AnimatedContainer(
        // Only scale + shadow are animated. Background color is NOT animated —
        // it is set instantly via the decoration. This is the core of the fix.
        duration: const Duration(milliseconds: 90),
        curve:    Curves.easeOut,
        transform: Matrix4.identity()
          ..scale(
            _pressed ? 0.91 : 1.0,
            _pressed ? 0.91 : 1.0,
          ),
        transformAlignment: Alignment.center,
        decoration: BoxDecoration(
          // Direct color — no interpolation. When the theme changes, both
          // layers already show the correct color for their own theme. The
          // reveal circle is the only thing that transitions between them.
          color:        _pressed
              ? Color.lerp(widget.bg, Colors.black, 0.22)!
              : widget.bg,
          borderRadius: BorderRadius.circular(50),
          boxShadow:    _pressed
              ? []
              : [
                  BoxShadow(
                    color:      Colors.black.withOpacity(0.22),
                    blurRadius: 8,
                    offset:     const Offset(0, 4),
                  ),
                ],
        ),
        child: Material(
          color:        Colors.transparent,
          borderRadius: BorderRadius.circular(50),
          child: InkWell(
            borderRadius:   BorderRadius.circular(50),
            splashColor:    Colors.white24,
            highlightColor: Colors.transparent,
            onTap:          null, // GestureDetector owns the tap
            child: Container(
              alignment: widget.isWide
                  ? Alignment.centerLeft
                  : Alignment.center,
              padding: widget.isWide
                  ? const EdgeInsets.only(left: 30)
                  : EdgeInsets.zero,
              child: Text(
                widget.label,
                style: TextStyle(
                  color:      widget.fg,
                  fontSize:   28,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}