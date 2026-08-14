import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'composer_controller.dart';

/// The native preview surface. Drop this anywhere in your Flutter tree; it
/// hosts the platform-native player (AVPlayer on iOS, ExoPlayer on Android).
///
/// ```dart
/// final controller = NativeVideoComposerController();
/// // ...
/// NativeVideoComposerView(controller: controller)
/// // then: await controller.onReady; await controller.setTimeline(edl);
/// ```
class NativeVideoComposerView extends StatelessWidget {
  const NativeVideoComposerView({
    super.key,
    required this.controller,
    this.backgroundColor = const Color(0xFF000000),
  });

  final NativeVideoComposerController controller;
  final Color backgroundColor;

  static const String _viewType = 'native_video_composer/preview';

  @override
  Widget build(BuildContext context) {
    Widget platformView;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      platformView = UiKitView(
        viewType: _viewType,
        creationParams: const <String, dynamic>{},
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: controller.attach,
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      // Hybrid composition gives correct z-ordering/gestures for a video surface.
      platformView = PlatformViewLink(
        viewType: _viewType,
        surfaceFactory: (context, controller) {
          return AndroidViewSurface(
            controller: controller as AndroidViewController,
            hitTestBehavior: PlatformViewHitTestBehavior.opaque,
            gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          );
        },
        onCreatePlatformView: (params) {
          final ctrl = PlatformViewsService.initSurfaceAndroidView(
            id: params.id,
            viewType: _viewType,
            layoutDirection: TextDirection.ltr,
            creationParams: const <String, dynamic>{},
            creationParamsCodec: const StandardMessageCodec(),
            onFocus: () => params.onFocusChanged(true),
          )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..addOnPlatformViewCreatedListener(controller.attach)
            ..create();
          return ctrl;
        },
      );
    } else {
      platformView = const ColoredBox(
        color: Color(0xFF000000),
        child: Center(
          child: Text(
            'native_video_composer supports iOS and Android only',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }

    return ColoredBox(color: backgroundColor, child: platformView);
  }
}
