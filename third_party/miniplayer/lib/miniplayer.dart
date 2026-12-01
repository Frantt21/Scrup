library miniplayer;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:miniplayer/src/miniplayer_will_pop_scope.dart';
import 'package:miniplayer/src/utils.dart';

export 'package:miniplayer/src/miniplayer_will_pop_scope.dart';

///Type definition for the builder function
typedef Widget MiniplayerBuilder(double height, double percentage);

///Type definition for onDismiss. Will be used in a future version.
typedef void DismissCallback(double percentage);

///Miniplayer class
class Miniplayer extends StatefulWidget {
  ///Required option to set the minimum and maximum height
  final double minHeight, maxHeight;

  ///Option to enable and set elevation for the miniplayer
  final double elevation;

  ///Central API-Element
  ///Provides a builder with useful information
  final MiniplayerBuilder builder;

  ///Option to set the animation curve
  final Curve curve;

  ///Sets the background-color of the miniplayer
  final Color backgroundColor;

  ///Option to set the animation duration
  final Duration duration;

  ///Allows you to use a global ValueNotifier with the current progress.
  ///This can be used to hide the BottomNavigationBar.
  final ValueNotifier<double>? valueNotifier;

  ///Deprecated
  @Deprecated(
      "Migrate onDismiss to onDismissed as onDismiss will be used differently in a future version.")
  final Function? onDismiss;

  ///If onDismissed is set, the miniplayer can be dismissed
  final Function? onDismissed;

  //Allows you to manually control the miniplayer in code
  final MiniplayerController? controller;

  ///Cuando es `true` y el panel está totalmente expandido se desactivan el tap
  ///y el arrastre del panel: el player expandido no se cierra por gestos sobre
  ///él (p. ej. mientras el sheet de letras está abierto). Se pasa un
  ///[ValueListenable] para poder cambiarlo en caliente desde la app.
  final ValueListenable<bool>? lockPanel;

  /// Color de fondo del panel. `null` = `canvasColor` + sombra (comportamiento
  /// original). Con un color translúcido/transparente la sombra desaparece y
  /// el builder pinta su propia tarjeta redondeada.
  final Color? panelColor;

  const Miniplayer({
    Key? key,
    required this.minHeight,
    required this.maxHeight,
    required this.builder,
    this.curve = Curves.easeOut,
    this.elevation = 0,
    this.backgroundColor = const Color(0x70000000),
    this.valueNotifier,
    this.duration = const Duration(milliseconds: 300),
    this.onDismiss,
    this.onDismissed,
    this.controller,
    this.lockPanel,
    this.panelColor,
  }) : super(key: key);

  @override
  _MiniplayerState createState() => _MiniplayerState();
}

class _MiniplayerState extends State<Miniplayer> with TickerProviderStateMixin {
  late ValueNotifier<double> heightNotifier;
  ValueNotifier<double> dragDownPercentage = ValueNotifier(0);

  ///Temporary variable as long as onDismiss is deprecated. Will be removed in a future version.
  Function? onDismissed;

  ///Current y position of drag gesture
  late double _dragHeight;

  ///Used to determine SnapPosition
  late double _startHeight;

  bool dismissed = false;

  bool animating = false;

  ///Counts how many updates were required for a distance (onPanUpdate) -> necessary to calculate the drag speed
  int updateCount = 0;

  StreamController<double> _heightController =
      StreamController<double>.broadcast();
  AnimationController? _animationController;

  void _statusListener(AnimationStatus status) {
    if (status == AnimationStatus.completed) _resetAnimationController();
  }

  void _resetAnimationController({Duration? duration}) {
    if (_animationController != null) _animationController!.dispose();
    _animationController = AnimationController(
      vsync: this,
      duration: duration ?? widget.duration,
    );
    _animationController!.addStatusListener(_statusListener);
    animating = false;
  }

  @override
  void initState() {
    if (widget.valueNotifier == null)
      heightNotifier = ValueNotifier(widget.minHeight);
    else
      heightNotifier = widget.valueNotifier!;

    _resetAnimationController();

    _dragHeight = heightNotifier.value;

    if (widget.controller != null)
      widget.controller!.addListener(controllerListener);

    if (widget.onDismissed != null)
      onDismissed = widget.onDismissed;
    else
      // ignore: deprecated_member_use_from_same_package
      onDismissed = widget.onDismiss;

    super.initState();
  }

  @override
  void dispose() {
    _heightController.close();
    if (_animationController != null) _animationController!.dispose();

    if (widget.controller != null)
      widget.controller!.removeListener(controllerListener);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = widget.lockPanel;
    if (lock == null) return _buildPanel(context, false);
    // Rebuild al cambiar el bloqueo (p. ej. al abrir/cerrar el sheet de letras).
    return ValueListenableBuilder<bool>(
      valueListenable: lock,
      builder: (context, locked, _) => _buildPanel(context, locked),
    );
  }

  Widget _buildPanel(BuildContext context, bool locked) {
    if (dismissed) return Container();

    return MiniplayerWillPopScope(
      onWillPop: () async {
        if (heightNotifier.value > widget.minHeight) {
          _snapToPosition(PanelState.MIN);
          return false;
        }
        return true;
      },
      child: ValueListenableBuilder(
        valueListenable: heightNotifier,
        builder: (BuildContext context, double height, Widget? _) {
          var _percentage = ((height - widget.minHeight)) /
              (widget.maxHeight - widget.minHeight);
          // El panel está realmente expandido AHORA (no solo durante un
          // arrastre: _dragHeight puede quedarse a una fracción de maxHeight
          // y dejar el recognizer de pan activo, robándole el arrastre
          // vertical a los hijos scrolleables, p. ej. la lista de letras).
          final bool atMax = height >= widget.maxHeight - 0.5;

          return Stack(
            alignment: Alignment.bottomCenter,
            children: [
              if (_percentage > 0)
                GestureDetector(
                  onTap: () => _animateToHeight(widget.minHeight),
                  child: Opacity(
                    opacity: borderDouble(
                        minRange: 0.0, maxRange: 1.0, value: _percentage),
                    child: Container(color: widget.backgroundColor),
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: height,
                  child: GestureDetector(
                    child: ValueListenableBuilder(
                      valueListenable: dragDownPercentage,
                      builder:
                          (BuildContext context, double value, Widget? child) {
                        if (value == 0) return child!;

                        return Opacity(
                          opacity: borderDouble(
                              minRange: 0.0,
                              maxRange: 1.0,
                              value: 1 - value * 0.8),
                          child: Transform.translate(
                            offset: Offset(0.0, widget.minHeight * value * 0.5),
                            child: child,
                          ),
                        );
                      },
                      child: Material(
                        // Con `panelColor` transparente el Material no debe
                        // pintar canvasColor encima del fondo del shell.
                        color: widget.panelColor,
                        child: Container(
                          constraints: BoxConstraints.expand(),
                          child: widget.builder(height, _percentage),
                          decoration: BoxDecoration(
                            // `panelColor` transparente (app): el fondo de la
                            // tarjeta lo pinta el builder con sus márgenes y
                            // radio; aquí no puede quedar la sombra del panel.
                            boxShadow: widget.panelColor == null
                                ? <BoxShadow>[
                                    BoxShadow(
                                        color: Colors.black45,
                                        blurRadius: widget.elevation,
                                        offset: Offset(0.0, 4))
                                  ]
                                : null,
                            color: widget.panelColor ??
                                Theme.of(context).canvasColor,
                          ),
                        ),
                      ),
                    ),
                    // Tap: SOLO expande desde el estado compacto. Un toque
                    // sobre el player ya expandido NO lo cierra (la app lo
                    // cierra con su botón [v] o arrastrando hacia abajo).
                    onTap: _dragHeight >= widget.maxHeight
                        ? null
                        : () => _snapToPosition(PanelState.MAX),
                    // Arrastre: desactivado COMPLETO cuando el panel está
                    // expandido y `locked` (p. ej. con el sheet de letras
                    // abierto): al bloquear los tres callbacks el recognizer
                    // no se crea y el player no se mueve aunque el arrastre
                    // empiece fuera del sheet (para no cerrar el player al
                    // querer cerrar las letras).
                    onPanStart: locked && atMax
                        ? null
                        : (details) {
                            _startHeight = _dragHeight;
                            updateCount = 0;

                            if (animating) _resetAnimationController();
                          },
                    onPanEnd: locked && atMax
                        ? null
                        : (details) async {
                      ///Calculates drag speed
                      double speed = (_dragHeight - _startHeight * _dragHeight <
                                  _startHeight
                              ? 1
                              : -1) /
                          updateCount *
                          100;

                      ///Define the percentage distance depending on the speed with which the widget should snap
                      double snapPercentage = 0.005;
                      if (speed <= 4)
                        snapPercentage = 0.2;
                      else if (speed <= 9)
                        snapPercentage = 0.08;
                      else if (speed <= 50) snapPercentage = 0.01;

                      ///Determine to which SnapPosition the widget should snap
                      PanelState snap = PanelState.MIN;

                      final _percentageMax = percentageFromValueInRange(
                          min: widget.minHeight,
                          max: widget.maxHeight,
                          value: _dragHeight);

                      ///Started from expanded state
                      if (_startHeight > widget.minHeight) {
                        if (_percentageMax > 1 - snapPercentage)
                          snap = PanelState.MAX;
                      }

                      ///Started from minified state
                      else {
                        if (_percentageMax > snapPercentage)
                          snap = PanelState.MAX;
                        else

                        ///DismissedPercentage > 0.2 -> dismiss
                        if (onDismissed != null &&
                            percentageFromValueInRange(
                                    min: widget.minHeight,
                                    max: 0,
                                    value: _dragHeight) >
                                snapPercentage) snap = PanelState.DISMISS;
                      }

                      ///Snap to position
                      _snapToPosition(snap);
                    },
                    onPanUpdate: locked && atMax
                        ? null
                        : (details) {
                            if (dismissed) return;

                            _dragHeight -= details.delta.dy;
                            updateCount++;

                            _handleHeightChange();
                          },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  ///Determines whether the panel should be updated in height or discarded
  void _handleHeightChange({bool animation = false}) {
    ///Drag above minHeight
    if (_dragHeight >= widget.minHeight) {
      if (dragDownPercentage.value != 0) dragDownPercentage.value = 0;

      if (_dragHeight > widget.maxHeight) return;

      heightNotifier.value = _dragHeight;
    }

    ///Drag below minHeight
    else if (onDismissed != null) {
      var percentageDown = borderDouble(
          minRange: 0.0,
          maxRange: 1.0,
          value: percentageFromValueInRange(
              min: widget.minHeight, max: 0, value: _dragHeight));

      if (dragDownPercentage.value != percentageDown)
        dragDownPercentage.value = percentageDown;

      if (percentageDown >= 1 && animation && !dismissed) {
        if (onDismissed != null) onDismissed!();
        setState(() {
          dismissed = true;
        });
      }
    }
  }

  ///Animates the panel height according to a SnapPoint
  void _snapToPosition(PanelState snapPosition) {
    switch (snapPosition) {
      case PanelState.MAX:
        _animateToHeight(widget.maxHeight);
        return;
      case PanelState.MIN:
        _animateToHeight(widget.minHeight);
        return;
      case PanelState.DISMISS:
        _animateToHeight(0);
        return;
    }
  }

  ///Animates the panel height to a specific value
  void _animateToHeight(final double h, {Duration? duration}) {
    if (_animationController == null) return;
    final startHeight = _dragHeight;

    if (duration != null) _resetAnimationController(duration: duration);

    Animation<double> _sizeAnimation = Tween(
      begin: startHeight,
      end: h,
    ).animate(
        CurvedAnimation(parent: _animationController!, curve: widget.curve));

    _sizeAnimation.addListener(() {
      if (_sizeAnimation.value == startHeight) return;

      _dragHeight = _sizeAnimation.value;

      _handleHeightChange(animation: true);
    });

    animating = true;
    _animationController!.forward(from: 0);
  }

  //Listener function for the controller
  void controllerListener() {
    if (widget.controller == null) return;
    if (widget.controller!.value == null) return;

    switch (widget.controller!.value!.height) {
      case -1:
        _animateToHeight(
          widget.minHeight,
          duration: widget.controller!.value!.duration,
        );
        break;
      case -2:
        _animateToHeight(
          widget.maxHeight,
          duration: widget.controller!.value!.duration,
        );
        break;
      case -3:
        _animateToHeight(
          0,
          duration: widget.controller!.value!.duration,
        );
        break;
      default:
        _animateToHeight(
          widget.controller!.value!.height.toDouble(),
          duration: widget.controller!.value!.duration,
        );
        break;
    }
  }
}

///-1 Min, -2 Max, -3 Dismiss
enum PanelState { MAX, MIN, DISMISS }

//ControllerData class. Used for the controller
class ControllerData {
  final int height;
  final Duration? duration;

  const ControllerData(this.height, this.duration);
}

//MiniplayerController class
class MiniplayerController extends ValueNotifier<ControllerData?> {
  MiniplayerController() : super(null);

  //Animates to a given height or state(expanded, dismissed, ...)
  void animateToHeight(
      {double? height, PanelState? state, Duration? duration}) {
    if (height == null && state == null)
      throw ("Miniplayer: One of the two parameters, height or status, is required.");

    if (height != null && state != null)
      throw ("Miniplayer: Only one of the two parameters, height or status, can be specified.");

    ControllerData? valBefore = value;

    if (state != null)
      value = ControllerData(state.heightCode, duration);
    else {
      if (height! < 0) return;

      value = ControllerData(height.round(), duration);
    }

    if (valBefore == value) notifyListeners();
  }
}
