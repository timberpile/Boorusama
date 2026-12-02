// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../boorus/booru/types.dart';
import '../../../../configs/config/providers.dart';
import '../../../../posts/post/providers.dart';
import '../../../syntax/providers.dart';
import '../routes/params.dart';
import '../widgets/search_page_scaffold.dart';

class DefaultSearchPage extends ConsumerWidget {
  const DefaultSearchPage({
    required this.params,
    super.key,
  });

  final SearchParams params;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final postRepo = ref.watch(originAwarePostRepoProvider(ref.watchConfig));

    return SearchPageScaffold(
      preserveOriginalQuery:
          ref.watchConfigAuth.booruType == BooruType.rule34video,
      params: params,
      textMatchers: [?ref.watch(queryMatcherProvider(ref.watchConfigAuth))],
      fetcher: (page, controler) => postRepo.getPostsFromController(
        controler.tagSet,
        page,
      ),
    );
  }
}
