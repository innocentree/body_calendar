import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:body_calendar/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// The shared paper source used by the casual visual system.
const AssetImage casualPaperTexture = AssetImage(
  'assets/textures/casual_paper_source.png',
);

/// Paints the paper source at a fixed density and mirrors it at every edge.
///
/// Mirrored shader tiling makes the generated source seamless without
/// stretching it to match each surface. A surface's size therefore changes
/// only how much paper is visible, not the scale of its grain.
class CasualTexturePainter extends CustomPainter {
  CasualTexturePainter({
    required this.image,
    required this.tint,
    required this.opacity,
    required this.textureScale,
    required this.borderRadius,
  });

  final ui.Image image;
  final Color tint;
  final double opacity;
  final double textureScale;
  final BorderRadius borderRadius;

  static const TileMode horizontalTileMode = TileMode.mirror;
  static const TileMode verticalTileMode = TileMode.mirror;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || opacity <= 0) return;

    // Preserve the paper's luminance variation around the requested tint.
    // A simple multiply would crush the grain on charcoal surfaces.
    const luminanceGain = 0.72;
    const referenceLuminance = 244.0 * luminanceGain;
    const redLuminance = 0.2126 * luminanceGain;
    const greenLuminance = 0.7152 * luminanceGain;
    const blueLuminance = 0.0722 * luminanceGain;
    final matrix = Float64List.fromList(<double>[
      textureScale,
      0,
      0,
      0,
      0,
      textureScale,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
    ]);
    final paint = Paint()
      ..shader = ui.ImageShader(
        image,
        horizontalTileMode,
        verticalTileMode,
        matrix,
        filterQuality: FilterQuality.medium,
      )
      ..colorFilter = ColorFilter.matrix(<double>[
        redLuminance,
        greenLuminance,
        blueLuminance,
        0,
        tint.r * 255 - referenceLuminance,
        redLuminance,
        greenLuminance,
        blueLuminance,
        0,
        tint.g * 255 - referenceLuminance,
        redLuminance,
        greenLuminance,
        blueLuminance,
        0,
        tint.b * 255 - referenceLuminance,
        0,
        0,
        0,
        opacity.clamp(0, 1),
        0,
      ]);

    canvas.save();
    canvas.clipRRect(borderRadius.toRRect(Offset.zero & size));
    canvas.drawRect(Offset.zero & size, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CasualTexturePainter oldDelegate) {
    return image != oldDelegate.image ||
        tint != oldDelegate.tint ||
        opacity != oldDelegate.opacity ||
        textureScale != oldDelegate.textureScale ||
        borderRadius != oldDelegate.borderRadius;
  }
}

/// A solid semantic color with a subtle, non-stretched paper layer.
///
/// The image stream listener is detached whenever the provider changes and on
/// dispose. Until the asset is ready this renders the solid base color, so an
/// asynchronous decode never causes a blank or transparent surface.
class CasualTexture extends StatefulWidget {
  const CasualTexture({
    super.key,
    required this.child,
    required this.color,
    this.tint,
    this.opacity = 0.32,
    this.textureScale = 0.18,
    this.borderRadius = BorderRadius.zero,
    this.imageProvider = casualPaperTexture,
    this.clipBehavior = Clip.antiAlias,
  })  : assert(opacity >= 0 && opacity <= 1),
        assert(textureScale > 0);

  final Widget child;
  final Color color;
  final Color? tint;
  final double opacity;
  final double textureScale;
  final BorderRadiusGeometry borderRadius;
  final ImageProvider imageProvider;
  final Clip clipBehavior;

  @override
  State<CasualTexture> createState() => _CasualTextureState();
}

class _CasualTextureState extends State<CasualTexture> {
  ImageStream? _imageStream;
  ImageInfo? _imageInfo;
  late final ImageStreamListener _imageListener = ImageStreamListener(
    _handleImage,
    onError: _handleImageError,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  @override
  void didUpdateWidget(CasualTexture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageProvider != widget.imageProvider) {
      _resolveImage();
    }
  }

  void _resolveImage() {
    final stream = widget.imageProvider.resolve(
      createLocalImageConfiguration(context),
    );
    if (stream.key == _imageStream?.key) return;

    _imageStream?.removeListener(_imageListener);
    _imageStream = stream;
    stream.addListener(_imageListener);
  }

  void _handleImage(ImageInfo imageInfo, bool synchronousCall) {
    if (!mounted) {
      imageInfo.dispose();
      return;
    }
    final previous = _imageInfo;
    setState(() => _imageInfo = imageInfo);
    previous?.dispose();
  }

  void _handleImageError(Object error, StackTrace? stackTrace) {
    if (!mounted || _imageInfo == null) return;
    final previous = _imageInfo;
    setState(() => _imageInfo = null);
    previous?.dispose();
  }

  @override
  void dispose() {
    _imageStream?.removeListener(_imageListener);
    _imageInfo?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _imageInfo?.image;
    final resolvedRadius = widget.borderRadius.resolve(
      Directionality.of(context),
    );
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: resolvedRadius,
      ),
      child: CustomPaint(
        painter: image == null
            ? null
            : CasualTexturePainter(
                image: image,
                tint: widget.tint ?? widget.color,
                opacity: widget.opacity,
                textureScale: widget.textureScale,
                borderRadius: resolvedRadius,
              ),
        child: widget.child,
      ),
    );
    if (widget.clipBehavior == Clip.none) return content;
    return ClipRRect(
      borderRadius: resolvedRadius,
      clipBehavior: widget.clipBehavior,
      child: content,
    );
  }
}

/// A reusable paper card with its outline and shadow painted independently.
class CasualTextureSurface extends StatelessWidget {
  const CasualTextureSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.color,
    this.tint,
    this.textureOpacity,
    this.textureScale = 0.18,
    this.borderRadius = 16,
    this.borderColor,
    this.showBorder = true,
    this.showShadow = false,
    this.clipBehavior = Clip.none,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final Color? tint;
  final double? textureOpacity;
  final double textureScale;
  final double borderRadius;
  final Color? borderColor;
  final bool showBorder;
  final bool showShadow;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = color ?? context.appGroupedSurface;
    final radius = BorderRadius.circular(borderRadius);

    return Container(
      margin: margin,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: radius,
        border: showBorder
            ? Border.all(color: borderColor ?? context.appSeparator)
            : null,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: CasualTexture(
        color: surface,
        tint: tint ?? surface,
        opacity: textureOpacity ?? (isDark ? 0.42 : 0.50),
        textureScale: textureScale,
        borderRadius: radius,
        clipBehavior: clipBehavior,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A textured primary action that preserves focus, hover, pressed, disabled,
/// and destructive semantics without relying on a gradient.
class CasualTextureButton extends StatefulWidget {
  const CasualTextureButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.onLongPress,
    this.backgroundColor,
    this.foregroundColor,
    this.pressedBackgroundColor,
    this.disabledBackgroundColor,
    this.disabledForegroundColor,
    this.isDestructive = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
    this.minimumSize = const Size(64, 50),
    this.borderRadius = 16,
    this.textureOpacity = 0.44,
    this.autofocus = false,
    this.focusNode,
  });

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget child;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? pressedBackgroundColor;
  final Color? disabledBackgroundColor;
  final Color? disabledForegroundColor;
  final bool isDestructive;
  final EdgeInsetsGeometry padding;
  final Size minimumSize;
  final double borderRadius;
  final double textureOpacity;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<CasualTextureButton> createState() => _CasualTextureButtonState();
}

class _CasualTextureButtonState extends State<CasualTextureButton> {
  bool _isPressed = false;
  bool _isHovered = false;
  bool _isFocused = false;

  bool get _isEnabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final normal = widget.backgroundColor ??
        (widget.isDestructive ? AppColors.error : context.appAction);
    final disabled = widget.disabledBackgroundColor ??
        context.appSeparator.withValues(alpha: isDark ? 0.72 : 0.78);
    final pressed = widget.pressedBackgroundColor ??
        Color.alphaBlend(Colors.black.withValues(alpha: 0.12), normal);
    final hovered = Color.alphaBlend(
      Colors.white.withValues(alpha: isDark ? 0.06 : 0.10),
      normal,
    );
    final background = !_isEnabled
        ? disabled
        : _isPressed
            ? pressed
            : (_isHovered || _isFocused)
                ? hovered
                : normal;
    final foreground = !_isEnabled
        ? widget.disabledForegroundColor ??
            context.appSecondaryText.withValues(alpha: 0.72)
        : widget.foregroundColor ?? Colors.white;
    final radius = BorderRadius.circular(widget.borderRadius);

    return Semantics(
      button: true,
      enabled: _isEnabled,
      onTap: widget.onPressed,
      onLongPress: _isEnabled ? widget.onLongPress : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: widget.minimumSize.width,
          minHeight: widget.minimumSize.height,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onPressed,
            onLongPress: widget.onLongPress,
            onHighlightChanged: (value) {
              if (_isPressed != value) setState(() => _isPressed = value);
            },
            onHover: (value) {
              if (_isHovered != value) setState(() => _isHovered = value);
            },
            onFocusChange: (value) {
              if (_isFocused != value) setState(() => _isFocused = value);
            },
            autofocus: widget.autofocus,
            focusNode: widget.focusNode,
            borderRadius: radius,
            splashFactory: NoSplash.splashFactory,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            excludeFromSemantics: true,
            child: CasualTexture(
              color: background,
              tint: background,
              opacity: _isEnabled ? widget.textureOpacity : 0.24,
              borderRadius: radius,
              child: Container(
                padding: widget.padding,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: _isFocused
                        ? foreground.withValues(alpha: 0.62)
                        : foreground.withValues(alpha: 0.14),
                    width: _isFocused ? 1.5 : 1,
                  ),
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: IconTheme(
                    data: IconThemeData(color: foreground, size: 20),
                    child: DefaultTextStyle.merge(
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: foreground,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
