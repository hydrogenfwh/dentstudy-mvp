// Web-only adapter for the LivLiv companion.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'dafeiyu_avatar.dart';

@JS('window.dentstudyMountLivLiv')
external JSFunction _mountPlayer(
    web.HTMLIFrameElement frame, JSFunction report);

class LivLivAvatar extends StatefulWidget {
  final DafeiyuPose pose;
  final String? expression;
  final int interactionSerial;
  final ValueChanged<DafeiyuPose> onPoseReady;
  const LivLivAvatar(
      {super.key,
      required this.pose,
      this.expression,
      required this.interactionSerial,
      required this.onPoseReady});

  @override
  State<LivLivAvatar> createState() => _LivLivAvatarState();
}

class _LivLivAvatarState extends State<LivLivAvatar> {
  web.HTMLIFrameElement? _frame;
  JSFunction? _unbind;
  bool _active = false;
  bool _loaded = false;
  bool _failed = false;
  int _poseRevision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A covered Flutter route can keep its platform views alive indefinitely.
    // Stop the embedded player as well as its outer event handlers.
    _active = TickerMode.valuesOf(context).enabled;
    if (!_active) {
      _releaseFrame();
      _failed = false;
    }
  }

  void _configureFrame(Object element) {
    if (!mounted || !_active) return;
    _releaseFrame();
    final frame = element as web.HTMLIFrameElement;
    _frame = frame;
    frame
      ..style.border = '0'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.pointerEvents = 'none'
      ..style.visibility = 'hidden'
      ..setAttribute('tabindex', '-1')
      ..setAttribute('title', 'LivLiv 测试角色');

    void report(String status) {
      if (!mounted || frame != _frame) return;
      if (status == 'failed') {
        _releaseFrame();
        setState(() => _failed = true);
      } else {
        _poseRevision++;
        setState(() => _loaded = status == 'ready');
        frame.style.visibility = _loaded ? 'visible' : 'hidden';
        _makePlatformViewTransparentToPointers();
      }
      _sendPose();
    }

    try {
      _unbind = _mountPlayer(frame, report.toJS);
      frame.src = 'livliv/frame.html?follow=1';
    } catch (_) {
      // A missing bridge must not leave an invisible, unbounded player.
      scheduleMicrotask(() => report('failed'));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && frame == _frame) _makePlatformViewTransparentToPointers();
    });
  }

  void _makePlatformViewTransparentToPointers() {
    (_frame?.parentElement as web.HTMLElement?)?.style.pointerEvents = 'none';
    (_frame?.closest('flt-platform-view') as web.HTMLElement?)
        ?.style
        .pointerEvents = 'none';
  }

  void _sendPose() {
    if (!_active || (!_loaded && !_failed)) return;
    final pose = widget.pose;
    final revision = ++_poseRevision;
    if (_loaded) {
      _frame?.contentWindow?.postMessage(
        jsonEncode({
          'type': 'dentstudy-livliv-pose',
          'pose': pose.name,
          'expression': widget.expression
        }).toJS,
        web.window.location.origin.toJS,
      );
    }
    // The static fallback still needs the bubble's dismissal timer. Discard
    // replaced poses (including repeats with a different interaction serial).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _poseRevision) widget.onPoseReady(pose);
    });
  }

  @override
  void didUpdateWidget(covariant LivLivAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pose != widget.pose ||
        oldWidget.expression != widget.expression ||
        oldWidget.interactionSerial != widget.interactionSerial) {
      _sendPose();
    }
  }

  void _releaseFrame() {
    _poseRevision++;
    _unbind?.callAsFunction();
    _unbind = null;
    _loaded = false;
    _frame?.src = 'about:blank';
    _frame = null;
  }

  @override
  void dispose() {
    _releaseFrame();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return const SizedBox.shrink();
    const icon = Center(child: Icon(Icons.face_rounded, size: 42));
    return IgnorePointer(
      child: Semantics(
        label: _failed ? 'LivLiv 静态形象' : 'LivLiv 备考搭子',
        image: true,
        child: _failed
            ? Image.asset('assets/livliv/kujira.webp',
                fit: BoxFit.contain,
                cacheWidth: 192,
                errorBuilder: (_, __, ___) => icon)
            : Stack(fit: StackFit.expand, children: [
                if (!_loaded) icon,
                HtmlElementView.fromTagName(
                    key: const ValueKey('livliv-frame'),
                    tagName: 'iframe',
                    onElementCreated: _configureFrame),
              ]),
      ),
    );
  }
}
