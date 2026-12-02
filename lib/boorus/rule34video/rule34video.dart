import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'rule34video_builder.dart';
import 'rule34video_repository.dart';

BooruComponents createRule34video() => BooruComponents(
  parser: DefaultBooruParser(config: BooruYamlConfigs.rule34video),
  createBuilder: Rule34VideoBuilder.new,
  createRepository: (ref) => Rule34VideoRepository(ref: ref),
);
