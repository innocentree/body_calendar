import 'package:body_calendar/features/settings/presentation/screens/settings_screen.dart';
import 'package:body_calendar/features/cloud_sync/data/services/cloud_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:table_calendar/table_calendar.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../workout/presentation/screens/workout_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../../../workout/presentation/screens/statistics_screen.dart';
import 'dart:async';
import 'package:body_calendar/features/calendar/presentation/widgets/rest_fab_overlay.dart';
import 'package:body_calendar/core/widgets/casual_texture.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const Color _editorialOrangeLight = Color(0xFFA1422B);
  static const Color _editorialOrangeDark = Color(0xFFF1B29C);
  static const Color _onEditorialOrangeDark = Color(0xFF34150F);

  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  CalendarFormat _calendarFormat = CalendarFormat.month;
  Map<DateTime, List<String>> _events = {};
  bool _showRestFab = false;
  Duration _restRemain = Duration.zero;
  final Offset _fabOffset = const Offset(0, 0);
  Timer? _restFabTimer;
  String? _lastShownSyncError;
  String? _lastShownUploadedAt;
  bool _showManualSyncSuccess = false;

  CloudSyncService get _cloudSyncService => GetIt.I<CloudSyncService>();

  Color _editorialOrange(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? _editorialOrangeDark
          : _editorialOrangeLight;

  Color _onEditorialOrange(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? _onEditorialOrangeDark
          : Colors.white;

  @override
  void initState() {
    super.initState();
    _selectedDay = _focusedDay;
    _loadEvents();
    _restoreRestFabState();
    _cloudSyncService.addListener(_handleCloudSyncChanged);
  }

  @override
  void dispose() {
    _cloudSyncService.removeListener(_handleCloudSyncChanged);
    _restFabTimer?.cancel();
    super.dispose();
  }

  void _handleCloudSyncChanged() {
    if (!mounted) return;

    final error = _cloudSyncService.lastError;
    if (error != null && error.isNotEmpty) {
      _lastShownSyncError = error;
    }

    final uploadedAt = _cloudSyncService.lastUploadedAt;
    if (!_cloudSyncService.isSyncing &&
        uploadedAt != null &&
        uploadedAt != _lastShownUploadedAt &&
        _cloudSyncService.lastError == null) {
      _lastShownUploadedAt = uploadedAt;
      _lastShownSyncError = null;
      if (_showManualSyncSuccess) {
        _showManualSyncSuccess = false;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('클라우드 동기화가 완료됐어요.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _restoreRestFabState() async {
    final prefs = await SharedPreferences.getInstance();
    final isVisible = prefs.getBool('rest_fab_visible') ?? false;
    final endMillis = prefs.getInt('rest_fab_end_time');

    if (!isVisible || endMillis == null) return;

    final endTime = DateTime.fromMillisecondsSinceEpoch(endMillis);
    final remain = endTime.difference(DateTime.now());
    if (remain.inSeconds <= 0) {
      await prefs.remove('rest_fab_visible');
      await prefs.remove('rest_fab_end_time');
      return;
    }

    setState(() {
      _showRestFab = true;
      _restRemain = remain;
    });

    _restFabTimer?.cancel();
    _restFabTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      final newRemain = endTime.difference(DateTime.now());
      if (newRemain.inSeconds <= 0) {
        timer.cancel();
        if (mounted) {
          setState(() {
            _showRestFab = false;
            _restRemain = Duration.zero;
          });
        }
        await prefs.remove('rest_fab_visible');
        await prefs.remove('rest_fab_end_time');
      } else {
        if (mounted) {
          setState(() {
            _restRemain = newRemain;
          });
        }
      }
    });
  }

  Future<void> _loadEvents() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys();
    final Map<DateTime, List<String>> loadedEvents = {};

    for (final key in keys) {
      if (key.startsWith('workouts_')) {
        final dateString = key.replaceFirst('workouts_', '');
        try {
          final date = DateTime.parse(dateString);
          final List<String> stored = prefs.getStringList(key) ?? [];
          final names = stored
              .map((json) {
                final map = jsonDecode(json);
                return map['name']?.toString() ?? '운동';
              })
              .where((name) => name.isNotEmpty)
              .toList();
          if (names.isNotEmpty) {
            loadedEvents[DateTime(date.year, date.month, date.day)] = names;
          }
        } catch (_) {}
      }
    }

    if (mounted) {
      setState(() {
        _events = loadedEvents;
      });
    }
  }

  List<String> _getEventsForDay(DateTime day) {
    return _events[DateTime(day.year, day.month, day.day)] ?? [];
  }

  void _onDaySelected(DateTime selectedDay, DateTime focusedDay) {
    setState(() {
      _selectedDay = selectedDay;
      _focusedDay = focusedDay;
    });
  }

  void _onFormatChanged(CalendarFormat format) {
    if (_calendarFormat != format) {
      setState(() {
        _calendarFormat = format;
      });
    }
  }

  void _onPageChanged(DateTime focusedDay) {
    _focusedDay = focusedDay;
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const SettingsScreen(),
      ),
    );
    await _loadEvents();
  }

  Future<void> _openStatistics() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const StatisticsScreen(),
      ),
    );
    await _loadEvents();
  }

  Future<void> _openWorkoutScreen() async {
    if (_selectedDay == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => WorkoutScreen(
          selectedDate: _selectedDay!,
        ),
      ),
    );
    await _loadEvents();
  }

  Future<void> _handleSyncPressed() async {
    if (_cloudSyncService.isSyncing) return;

    final state = _cloudSyncService.visualState;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).bottomSheetTheme.backgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _syncIconForState(state),
                      color: _syncColorForState(context, state),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _syncTitleForState(state),
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  _buildSyncDetailText(),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.color
                            ?.withValues(alpha: 0.8),
                      ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _openSettings();
                        },
                        child: const Text('설정 열기'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          Navigator.pop(context);
                          _showManualSyncSuccess = true;
                          final result =
                              await _cloudSyncService.uploadSnapshot();
                          if (!result.success) {
                            _showManualSyncSuccess = false;
                          }
                          if (!mounted) return;
                          setState(() {});
                        },
                        icon: const Icon(Icons.cloud_upload_rounded),
                        label: const Text('지금 동기화'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _syncTitleForState(CloudSyncVisualState state) {
    switch (state) {
      case CloudSyncVisualState.synced:
        return '클라우드 동기화 완료';
      case CloudSyncVisualState.syncing:
        return '클라우드 동기화 중';
      case CloudSyncVisualState.unsynced:
        return '클라우드 동기화 필요';
      case CloudSyncVisualState.unavailable:
        return '클라우드 동기화 미설정';
    }
  }

  String _buildSyncDetailText() {
    final parts = <String>[_cloudSyncService.statusLabel];

    if (_cloudSyncService.currentUserEmail != null) {
      parts.add('계정: ${_cloudSyncService.currentUserEmail}');
    }
    if (_cloudSyncService.lastUploadedAt != null) {
      parts
          .add('마지막 업로드: ${_formatSyncIso(_cloudSyncService.lastUploadedAt!)}');
    }
    if (_cloudSyncService.lastLocalChangeAt != null) {
      parts.add(
          '마지막 로컬 변경: ${_formatSyncIso(_cloudSyncService.lastLocalChangeAt!)}');
    }
    if (_cloudSyncService.lastError != null &&
        _cloudSyncService.lastError!.isNotEmpty) {
      parts.add('최근 오류: ${_cloudSyncService.lastError!}');
    }

    return parts.join('\n');
  }

  String _formatSyncIso(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    return DateFormat('yyyy.MM.dd HH:mm:ss').format(parsed.toLocal());
  }

  IconData _syncIconForState(CloudSyncVisualState state) {
    switch (state) {
      case CloudSyncVisualState.synced:
        return Icons.cloud_done_rounded;
      case CloudSyncVisualState.syncing:
        return Icons.cloud_sync_rounded;
      case CloudSyncVisualState.unsynced:
        return Icons.cloud_off_rounded;
      case CloudSyncVisualState.unavailable:
        return Icons.cloud_off_rounded;
    }
  }

  Color _syncColorForState(BuildContext context, CloudSyncVisualState state) {
    switch (state) {
      case CloudSyncVisualState.synced:
        return AppColors.success;
      case CloudSyncVisualState.syncing:
        return Theme.of(context).colorScheme.primary;
      case CloudSyncVisualState.unsynced:
        return AppColors.warning;
      case CloudSyncVisualState.unavailable:
        return Theme.of(context).disabledColor;
    }
  }

  Widget _buildViewToggleButton(String text, CalendarFormat format) {
    final isSelected = _calendarFormat == format;
    final accent = _editorialOrange(context);
    return InkWell(
      onTap: () => _onFormatChanged(format),
      borderRadius: BorderRadius.circular(3),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: isSelected
                ? _onEditorialOrange(context)
                : Theme.of(context).textTheme.bodyMedium?.color,
            fontWeight: FontWeight.w700,
            fontSize: 13,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }

  Widget _buildWeekCapsule(
    BuildContext context,
    DateTime day, {
    required bool isSelected,
    required bool isToday,
  }) {
    final hasEvent = _getEventsForDay(day).isNotEmpty;
    final accent = _editorialOrange(context);
    final backgroundColor = isToday
        ? context.appElevatedSurface.withValues(alpha: 0.82)
        : Colors.transparent;
    final borderColor = isSelected
        ? accent
        : (isToday
            ? context.appSeparator
            : context.appSeparator.withValues(alpha: 0.72));
    final textColor = isSelected
        ? _onEditorialOrange(context)
        : isToday
            ? Theme.of(context).textTheme.bodyLarge?.color ?? Colors.white
            : Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.color
                    ?.withValues(alpha: 0.72) ??
                Colors.grey;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      decoration: BoxDecoration(
        color: isSelected ? accent : backgroundColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            DateFormat.E('en_US').format(day)[0],
            style: TextStyle(
              color: textColor.withValues(alpha: 0.66),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${day.day}',
            style: TextStyle(
              color: textColor,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: hasEvent ? 14 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: hasEvent
                  ? (isSelected ? _onEditorialOrange(context) : accent)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthDayCell(
    BuildContext context,
    DateTime day, {
    required bool hasEvents,
    required bool isSelected,
    required bool isToday,
    Color? textColorOverride,
  }) {
    final theme = Theme.of(context);
    final accent = _editorialOrange(context);
    final Color? textColor = isSelected
        ? _onEditorialOrange(context)
        : isToday
            ? accent
            : textColorOverride ??
                (theme.brightness == Brightness.dark
                    ? theme.textTheme.bodyMedium?.color
                    : const Color(0xFF101828));

    final BoxDecoration? dateDecoration = isSelected
        ? BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
          )
        : isToday
            ? BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(
                  color: accent,
                  width: 1.2,
                ),
              )
            : hasEvents
                ? BoxDecoration(
                    color: accent.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  )
                : null;

    final Color markerColor = accent;

    return Center(
      child: SizedBox(
        width: 40,
        height: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: dateDecoration,
              alignment: Alignment.center,
              child: Text(
                '${day.day}',
                style: TextStyle(
                  color: textColor,
                  fontWeight: hasEvents || isSelected || isToday
                      ? FontWeight.w700
                      : FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: 14,
              height: 8,
              child: Center(
                child: hasEvents
                    ? Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: markerColor,
                          shape: BoxShape.circle,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);
    final calendarRowHeight = _calendarFormat == CalendarFormat.week
        ? 85 + ((textScale - 1) * 18)
        : 52 + ((textScale - 1) * 12);

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const SizedBox.shrink(),
            actions: [
              AnimatedBuilder(
                animation: _cloudSyncService,
                builder: (context, _) {
                  final state = _cloudSyncService.visualState;
                  return IconButton(
                    icon: Icon(
                      _syncIconForState(state),
                      color: _syncColorForState(context, state),
                    ),
                    tooltip: _cloudSyncService.statusLabel,
                    onPressed: _handleSyncPressed,
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.settings),
                tooltip: '설정',
                onPressed: _openSettings,
              ),
              IconButton(
                icon: const Icon(Icons.analytics),
                tooltip: '통계',
                onPressed: _openStatistics,
              ),
            ],
          ),
          body: CasualTexture(
            color: context.appGroupedBackground,
            opacity:
                Theme.of(context).brightness == Brightness.dark ? 0.16 : 0.28,
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 120),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PUMPING DAY  /  TRAINING LOG',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: _editorialOrange(context),
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.4,
                                  ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '운동 캘린더',
                          style: GoogleFonts.notoSansKr(
                            color: context.appPrimaryText,
                            fontSize: 34,
                            height: 1.12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1.3,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _selectedDay == null
                              ? '기록을 남긴 날과 훈련의 흐름을 한눈에 확인하세요.'
                              : DateFormat(
                                  'yyyy년 M월 d일 EEEE',
                                  'ko_KR',
                                ).format(_selectedDay!),
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: context.appSecondaryText,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          height: 1,
                          color: context.appSeparator,
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                border: Border.all(color: context.appSeparator),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildViewToggleButton(
                                    '월간',
                                    CalendarFormat.month,
                                  ),
                                  _buildViewToggleButton(
                                    '주간',
                                    CalendarFormat.week,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: CasualTextureSurface(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
                      color: context.appGroupedSurface,
                      borderRadius: 5,
                      borderColor: context.appSeparator,
                      child: TableCalendar(
                        locale: 'ko_KR',
                        firstDay: DateTime.utc(2020, 1, 1),
                        lastDay: DateTime.utc(2030, 12, 31),
                        focusedDay: _focusedDay,
                        calendarFormat: _calendarFormat,
                        rowHeight: calendarRowHeight,
                        daysOfWeekHeight: 16 + ((textScale - 1) * 10),
                        daysOfWeekVisible:
                            _calendarFormat == CalendarFormat.month,
                        selectedDayPredicate: (day) =>
                            isSameDay(_selectedDay, day),
                        onDaySelected: _onDaySelected,
                        onFormatChanged: _onFormatChanged,
                        onPageChanged: _onPageChanged,
                        eventLoader: _getEventsForDay,
                        calendarStyle: CalendarStyle(
                          outsideDaysVisible: false,
                          weekendTextStyle: TextStyle(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.red[300]
                                    : const Color(0xFFB42318),
                            fontWeight: FontWeight.w600,
                          ),
                          holidayTextStyle: TextStyle(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.red[300]
                                    : const Color(0xFFB42318),
                            fontWeight: FontWeight.w600,
                          ),
                          selectedDecoration: BoxDecoration(
                            color: _editorialOrange(context),
                            shape: BoxShape.circle,
                          ),
                          selectedTextStyle: TextStyle(
                            color: _onEditorialOrange(context),
                            fontWeight: FontWeight.w700,
                          ),
                          todayDecoration: BoxDecoration(
                            color: _editorialOrange(context)
                                .withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _editorialOrange(context),
                              width: 1.2,
                            ),
                          ),
                          todayTextStyle: TextStyle(
                            color: _editorialOrange(context),
                            fontWeight: FontWeight.w700,
                          ),
                          defaultTextStyle: TextStyle(
                            color:
                                Theme.of(context).textTheme.bodyMedium?.color,
                            fontWeight: FontWeight.w600,
                          ),
                          markerDecoration: BoxDecoration(
                            color: _editorialOrange(context),
                            shape: BoxShape.circle,
                          ),
                        ),
                        headerStyle: HeaderStyle(
                          formatButtonVisible: false,
                          titleCentered: true,
                          headerPadding:
                              const EdgeInsets.symmetric(vertical: 8),
                          titleTextStyle: GoogleFonts.notoSansKr(
                            fontSize:
                                22 / (textScale > 1.25 ? textScale / 1.25 : 1),
                            fontWeight: FontWeight.w800,
                            color:
                                Theme.of(context).textTheme.titleLarge?.color,
                          ),
                          leftChevronIcon: Icon(
                            Icons.arrow_back_rounded,
                            color: Theme.of(context).iconTheme.color,
                            size: 20,
                          ),
                          rightChevronIcon: Icon(
                            Icons.arrow_forward_rounded,
                            color: Theme.of(context).iconTheme.color,
                            size: 20,
                          ),
                        ),
                        calendarBuilders: CalendarBuilders(
                          defaultBuilder: (context, day, focusedDay) {
                            if (_calendarFormat == CalendarFormat.week) {
                              return _buildWeekCapsule(
                                context,
                                day,
                                isSelected: false,
                                isToday: isSameDay(day, DateTime.now()),
                              );
                            }
                            final isWeekend =
                                day.weekday == DateTime.saturday ||
                                    day.weekday == DateTime.sunday;
                            return _buildMonthDayCell(
                              context,
                              day,
                              hasEvents: _getEventsForDay(day).isNotEmpty,
                              isSelected: false,
                              isToday: false,
                              textColorOverride: isWeekend
                                  ? (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.red[300]
                                      : const Color(0xFFB42318))
                                  : null,
                            );
                          },
                          selectedBuilder: (context, day, focusedDay) {
                            if (_calendarFormat == CalendarFormat.week) {
                              return _buildWeekCapsule(
                                context,
                                day,
                                isSelected: true,
                                isToday: isSameDay(day, DateTime.now()),
                              );
                            }
                            return _buildMonthDayCell(
                              context,
                              day,
                              hasEvents: _getEventsForDay(day).isNotEmpty,
                              isSelected: true,
                              isToday: false,
                            );
                          },
                          todayBuilder: (context, day, focusedDay) {
                            if (_calendarFormat == CalendarFormat.week) {
                              return _buildWeekCapsule(
                                context,
                                day,
                                isSelected: false,
                                isToday: true,
                              );
                            }
                            return _buildMonthDayCell(
                              context,
                              day,
                              hasEvents: _getEventsForDay(day).isNotEmpty,
                              isSelected: false,
                              isToday: true,
                            );
                          },
                          markerBuilder: (context, day, events) {
                            return const SizedBox.shrink();
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Builder(
                      builder: (context) {
                        final events = _selectedDay == null
                            ? const <String>[]
                            : _getEventsForDay(_selectedDay!);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'TRAINING NOTES',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: _editorialOrange(context),
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.2,
                                        ),
                                  ),
                                ),
                                Text(
                                  '${events.length.toString().padLeft(2, '0')} SESSION',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        color: context.appSecondaryText,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(height: 1, color: context.appSeparator),
                            if (_selectedDay == null || events.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 28),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '—',
                                      style: TextStyle(
                                        color: _editorialOrange(context),
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _selectedDay == null
                                                ? '날짜를 선택해보세요'
                                                : '아직 기록된 운동이 없어요',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            '오른쪽 아래 버튼으로 운동 기록을 시작할 수 있어요.',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(
                                                  color:
                                                      context.appSecondaryText,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              ...events.indexed.map((entry) {
                                final index = entry.$1;
                                final name = entry.$2.split('#').first;
                                return Column(
                                  children: [
                                    Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: _openWorkoutScreen,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 18,
                                          ),
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 38,
                                                child: Text(
                                                  '${index + 1}'
                                                      .padLeft(2, '0'),
                                                  style: GoogleFonts.robotoMono(
                                                    color: _editorialOrange(
                                                        context),
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      name,
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .titleMedium
                                                          ?.copyWith(
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      'COMPLETE  ·  기록 보기',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: context
                                                                .appSecondaryText,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            letterSpacing: 0.5,
                                                          ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 19,
                                                color: context.appSecondaryText,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      height: 1,
                                      color: context.appSeparator,
                                    ),
                                  ],
                                );
                              }),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          floatingActionButton: Hero(
            tag: 'calendar-add-workout',
            child: CasualTextureButton(
              onPressed: _openWorkoutScreen,
              backgroundColor: _editorialOrange(context),
              foregroundColor: _onEditorialOrange(context),
              borderRadius: 5,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded),
                  SizedBox(width: 8),
                  Text('운동 추가'),
                ],
              ),
            ),
          ),
        ),
        if (!isSameDay(_focusedDay, DateTime.now()))
          Positioned(
            left: 20,
            bottom: MediaQuery.of(context).padding.bottom + 84,
            child: CasualTextureButton(
              onPressed: () {
                setState(() {
                  _focusedDay = DateTime.now();
                  _selectedDay = DateTime.now();
                });
              },
              backgroundColor: context.appGroupedSurface,
              foregroundColor: _editorialOrange(context),
              minimumSize: const Size(0, 44),
              borderRadius: 5,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.today, size: 18),
                  SizedBox(width: 8),
                  Text('오늘로 이동'),
                ],
              ),
            ),
          ),
        const RestFabOverlay(),
      ],
    );
  }
}
