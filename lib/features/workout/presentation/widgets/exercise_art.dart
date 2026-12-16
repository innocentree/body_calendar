import 'package:flutter/material.dart';

import 'exercise_art_catalog.dart';

/// The small, deliberately conservative set of reusable exercise illustrations.
enum ExerciseArtCategory { bench, dumbbell, cable, squat, generic }

/// Selects an illustration only when the exercise name or equipment makes the
/// depicted category explicit. Unknown and custom exercises use [generic].
ExerciseArtCategory exerciseArtCategoryFor({
  required String exerciseName,
  String? equipment,
}) {
  final name = _normalized(exerciseName);
  final gear = _normalized(equipment ?? '');

  if (name == '벤치프레스:바벨' && gear == '바벨') {
    return ExerciseArtCategory.bench;
  }
  if (name == '인클라인프레스:덤벨' && gear == '덤벨') {
    return ExerciseArtCategory.dumbbell;
  }
  if (name == '트라이셉스푸시다운:스트레이트바' && gear == '케이블') {
    return ExerciseArtCategory.cable;
  }
  if (name == '스쿼트:바벨' && gear == '바벨') {
    return ExerciseArtCategory.squat;
  }
  return ExerciseArtCategory.generic;
}

String exerciseArtAssetFor({
  required String exerciseName,
  String? equipment,
}) {
  final category = exerciseArtCategoryFor(
    exerciseName: exerciseName,
    equipment: equipment,
  );
  if (category != ExerciseArtCategory.generic) {
    return 'assets/exercise_art/${category.name}.png';
  }

  final catalogAsset = exerciseArtCatalogAssetFor(
    exerciseName,
    equipment ?? '',
  );
  return catalogAsset ?? 'assets/exercise_art/generic.png';
}

String _normalized(String value) => value.toLowerCase().replaceAll(' ', '');

/// Displays the reusable exercise illustration on a paper-like surface.
///
/// [BoxFit.contain] preserves the full pose and equipment at every size. The
/// optional [imageProvider] is useful for previews and tests; production callers
/// can simply pass an exercise name and its equipment.
class ExerciseArt extends StatelessWidget {
  const ExerciseArt({
    super.key,
    required this.exerciseName,
    this.equipment,
    this.height = 152,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.imageProvider,
  });

  final String exerciseName;
  final String? equipment;
  final double height;
  final BorderRadius borderRadius;
  final ImageProvider? imageProvider;

  ExerciseArtCategory get category => exerciseArtCategoryFor(
        exerciseName: exerciseName,
        equipment: equipment,
      );

  String get assetPath => exerciseArtAssetFor(
        exerciseName: exerciseName,
        equipment: equipment,
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paperColor =
        isDark ? const Color(0xFF302E28) : const Color(0xFFF5F0E3);

    return Semantics(
      image: true,
      label: '$exerciseName 운동 예시',
      child: ClipRRect(
        borderRadius: borderRadius,
        child: ColoredBox(
          color: paperColor,
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Image(
                image: imageProvider ?? AssetImage(assetPath),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                semanticLabel: '$exerciseName 운동 예시',
                errorBuilder: imageProvider != null ||
                        assetPath == 'assets/exercise_art/generic.png'
                    ? null
                    : (context, error, stackTrace) => Image.asset(
                          'assets/exercise_art/generic.png',
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                          semanticLabel: '$exerciseName 운동 예시',
                        ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
