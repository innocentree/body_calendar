import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_calendar/features/workout/presentation/widgets/exercise_art.dart';
import 'package:body_calendar/features/workout/presentation/widgets/exercise_art_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('exerciseArtCategoryFor', () {
    test('uses a specific illustration only for explicit matches', () {
      expect(
        exerciseArtCategoryFor(
          exerciseName: '벤치 프레스: 바벨',
          equipment: '바벨',
        ),
        ExerciseArtCategory.bench,
      );
      expect(
        exerciseArtCategoryFor(
          exerciseName: '인클라인 프레스: 덤벨',
          equipment: '덤벨',
        ),
        ExerciseArtCategory.dumbbell,
      );
      expect(
        exerciseArtCategoryFor(
          exerciseName: '트라이셉스 푸시다운: 스트레이트 바',
          equipment: '케이블',
        ),
        ExerciseArtCategory.cable,
      );
      expect(
        exerciseArtCategoryFor(
          exerciseName: '스쿼트: 바벨',
          equipment: '바벨',
        ),
        ExerciseArtCategory.squat,
      );
    });

    test('falls back to generic for close variants and equipment-only matches',
        () {
      for (final exercise in <({String name, String? equipment})>[
        (name: '벤치 프레스: 덤벨', equipment: '덤벨'),
        (name: '인클라인 프레스: 바벨', equipment: '바벨'),
        (name: '오버헤드 프레스: 덤벨', equipment: '덤벨'),
        (name: '바이셉스 컬: 덤벨', equipment: '덤벨'),
        (name: '트라이셉스 푸시다운: 로프', equipment: '케이블'),
        (name: '트라이셉스 푸시다운: V-바', equipment: '케이블'),
        (name: '랫 풀다운: 와이드 그립', equipment: '케이블 머신'),
        (name: '스쿼트: 스미스 머신', equipment: '스미스 머신'),
        (name: '스쿼트: 덤벨', equipment: '덤벨'),
        (name: '프론트 스쿼트: 바벨', equipment: '바벨'),
        (name: '레그 프레스', equipment: '머신'),
        (name: '푸시업', equipment: '맨몸'),
        (name: '내 운동', equipment: '사용자 추가'),
        (name: '벤치 딥스', equipment: '맨몸'),
        (name: '혼합 운동', equipment: '덤벨/바벨'),
        (name: '', equipment: null),
      ]) {
        expect(
          exerciseArtCategoryFor(
            exerciseName: exercise.name,
            equipment: exercise.equipment,
          ),
          ExerciseArtCategory.generic,
          reason: exercise.name,
        );
      }
    });

    test('returns the matching asset path', () {
      expect(
        exerciseArtAssetFor(
          exerciseName: '트라이셉스 푸시다운: 스트레이트 바',
          equipment: '케이블',
        ),
        'assets/exercise_art/cable.png',
      );
      expect(
        exerciseArtAssetFor(
          exerciseName: '오버헤드 프레스: 덤벨',
          equipment: '덤벨',
        ),
        'assets/exercise_art/catalog/001.png',
      );
      expect(
        exerciseArtAssetFor(exerciseName: '알 수 없는 운동'),
        'assets/exercise_art/generic.png',
      );
    });

    test('catalog manifest has one stable path for every bundled exercise', () {
      expect(exerciseArtCatalog, hasLength(182));
      expect(exerciseArtCatalog.values.toSet(), hasLength(182));
      expect(
        exerciseArtCatalog.values,
        everyElement(
          matches(RegExp(r'^assets/exercise_art/catalog/\d{3}\.png$')),
        ),
      );
      expect(
        exerciseArtCatalog['러닝머신\u0000머신'],
        'assets/exercise_art/catalog/175.png',
      );
      expect(
        exerciseArtCatalog['마운틴 클라이머\u0000맨몸'],
        'assets/exercise_art/catalog/181.png',
      );
    });

    test('every catalog illustration asset exists', () {
      for (final entry in exerciseArtCatalog.entries) {
        expect(
          File(entry.value).existsSync(),
          isTrue,
          reason: '${entry.key.split('\u0000').first}: ${entry.value}',
        );
      }
    });

    test('catalog manifest follows the bundled JSON order exactly', () {
      final catalogJson = jsonDecode(
        File('assets/data/exercises.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final exercises = catalogJson.values
          .cast<Map<String, dynamic>>()
          .expand(
            (category) => (category['exercises'] as List<dynamic>)
                .cast<Map<String, dynamic>>(),
          )
          .toList();

      for (final entry in exercises.asMap().entries) {
        final exercise = entry.value;
        final key = exerciseArtCatalogKey(
          exercise['name'] as String,
          exercise['equipment'] as String,
        );
        expect(
          exerciseArtCatalog[key],
          'assets/exercise_art/catalog/${(entry.key).toString().padLeft(3, '0')}.png',
          reason: exercise['name'] as String,
        );
      }
    });

    test('requires an exact name and equipment pair for catalog art', () {
      expect(
        exerciseArtAssetFor(
          exerciseName: '오버헤드 프레스: 덤벨',
          equipment: '바벨',
        ),
        'assets/exercise_art/generic.png',
      );
      expect(
        exerciseArtAssetFor(
          exerciseName: '내 운동',
          equipment: '사용자 추가',
        ),
        'assets/exercise_art/generic.png',
      );
    });

    test('uses the unique catalog name when legacy equipment is missing', () {
      expect(
        exerciseArtAssetFor(exerciseName: '오버헤드 프레스: 덤벨'),
        'assets/exercise_art/catalog/001.png',
      );
      expect(
        exerciseArtAssetFor(exerciseName: '벤치 프레스: 바벨'),
        'assets/exercise_art/catalog/022.png',
      );
      expect(
        exerciseArtAssetFor(exerciseName: '스쿼트: 바벨', equipment: ''),
        'assets/exercise_art/catalog/150.png',
      );
    });

    test('keeps unregistered legacy and custom names on generic art', () {
      expect(
        exerciseArtAssetFor(exerciseName: '삭제된 과거 운동'),
        'assets/exercise_art/generic.png',
      );
      expect(
        exerciseArtAssetFor(exerciseName: '내 운동', equipment: ''),
        'assets/exercise_art/generic.png',
      );
    });
  });

  testWidgets('uses contain fit and theme-aware paper colors', (tester) async {
    final transparentPixel = MemoryImage(
      Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLzWQAAAABJRU5ErkJggg==',
        ),
      ),
    );

    Future<Color> pumpWith(Brightness brightness) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: ExerciseArt(
              exerciseName: '덤벨 컬',
              equipment: '덤벨',
              imageProvider: transparentPixel,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
      return tester
          .widget<ColoredBox>(
            find.descendant(
              of: find.byType(ExerciseArt),
              matching: find.byType(ColoredBox),
            ),
          )
          .color;
    }

    expect(await pumpWith(Brightness.light), const Color(0xFFF5F0E3));
    expect(await pumpWith(Brightness.dark), const Color(0xFF302E28));
    expect(find.bySemanticsLabel('덤벨 컬 운동 예시'), findsWidgets);
  });
}
