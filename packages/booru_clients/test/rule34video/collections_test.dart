import 'package:booru_clients/src/rule34video/collections.dart';
import 'package:html/parser.dart' show parse;
import 'package:test/test.dart';

void main() {
  test(
    'Member info is scoped to the requested member and keeps line breaks',
    () {
      const html = '''<section class="ma-hero" data-rdp-hero data-user-id="42">
      <h1 id="rdp-name">Creator</h1>
      <span class="ma-av"><img src="/contents/avatars/42.jpg"></span>
      <img class="ma-hero__cover" src="https://example.invalid/contents/avatars/cover.jpg">
      </section><p class="ma-about">First line<br>Second line</p>
      <dl class="ma-dl"><dt>Joined</dt><dd>2025</dd></dl>
      <div class="ma-stats--pub"><div class="ma-stat"><b>1,230</b><span>Videos</span></div></div>''';
      final member = parseRule34VideoMember(html, 42);
      expect(member.name, 'Creator');
      expect(member.avatar?.path, '/contents/avatars/42.jpg');
      expect(member.cover, isNull);
      expect(member.about, 'First line\nSecond line');
      expect(member.facts, {'Joined': '2025'});
      expect(member.counts, {'Videos': 1230});
      expect(() => parseRule34VideoMember(html, 43), throwsFormatException);
    },
  );

  test('Member video tabs each follow their own continuation field', () {
    for (final (block, path, field) in const [
      (rule34VideoMemberVideosBlock, 'videos', 'from_videos'),
      (rule34VideoMemberFavoritesBlock, 'favourites/videos', 'from_fav_videos'),
    ]) {
      final url = rule34VideoCollectionUri('/members/42/$path/', block, 2);
      expect(url.queryParameters[field], '2');
      expect(rule34VideoAllowsCollection(url), isTrue);
      final markup =
          '<div id="${block}_items"></div>'
          '<nav id="${block}_pagination"><a data-block-id="$block" data-parameters="sort_by:;$field:02"></a></nav>';
      expect(parseRule34VideoMemberVideoList(markup, block, 1).hasMore, isTrue);
      expect(
        parseRule34VideoMemberVideoList(markup, block, 2).hasMore,
        isFalse,
      );
    }
  });

  test('Playlist watch markup supplies the canonical video and pagination', () {
    final playlist = parseRule34VideoPlaylistVideos(
      parse('''
        <div data-playlist-watch="17" data-rd-plp-pages="2" data-rd-plp-total="30">
          <div class="playlist_sidebar_items">
            <div class="item thumb" data-rd-vid="7">
              <a data-playlist-item="/video/7/example/?playlist_id=17"
                  href="#v=7" data-rd-plp-title="Example" data-rd-plp-sec="61">
                <img class="thumb" data-playlist-lazy-src="/contents/videos_screenshots/7.jpg">
              </a>
            </div>
          </div>
        </div>
      '''),
      1,
    );
    expect(playlist.items.single.detailPath, '/video/7/example/');
    expect(playlist.items.single.title, 'Example');
    expect(playlist.items.single.durationSeconds, 61);
    expect(playlist.total, 30);
    expect(playlist.hasMore, isTrue);
  });

  test(
    'Playlist cards and playlist watch rows yield canonical local targets',
    () {
      const block = rule34VideoMemberPlaylistsBlock;
      final listing = parseRule34VideoPlaylists(
        parse(
          '''<div id="${block}_items">
      <div class="item ma-pl" data-id="17" data-count="4">
        <a class="ma-thumb" href="/playlists/17/example/"><img class="thumb" src="/contents/videos_screenshots/17.jpg"></a>
        <a class="ma-v__t">Playlist</a>
      </div>
      <div class="item ma-pl" data-id="18"><a class="ma-thumb" href="https://example.invalid/playlists/18/example/"></a>
        <a class="ma-v__t">Foreign</a>
      </div>
      </div><nav id="${block}_pagination"><a data-block-id="$block" data-parameters="sort_by:;from_playlists:2"></a></nav>''',
        ),
        block,
        1,
      );
      expect(listing.items.single.path, '/playlists/17/example/');
      expect(listing.items.single.videoCount, 4);
      expect(listing.hasMore, isTrue);
      final continuation = rule34VideoCollectionUri(
        '/members/42/playlists/',
        block,
        2,
        from: listing.nextPageParameter,
      );
      expect(continuation.queryParameters['from_playlists'], '2');
      expect(rule34VideoAllowsCollection(continuation), isTrue);

      final videos = parseRule34VideoPlaylistVideos(
        parse(
          '''<aside id="$rule34VideoPlaylistBlock" data-rd-plp-pages="2" data-rd-plp-total="4">
      <div id="${rule34VideoPlaylistBlock}_items">
        <div class="item rd-plr" data-rd-vid="7" data-rd-plp-sec="61">
          <a class="rd-plr__a" href="/video/7/example/?playlist_id=17">
            <img class="thumb" data-playlist-lazy-src="/contents/videos_screenshots/7.jpg">
            <span class="rd-plr__t">Example video</span>
          </a>
        </div>
      </div></aside>''',
        ),
        1,
      );
      expect(videos.items.single.detailPath, '/video/7/example/');
      expect(videos.items.single.durationSeconds, 61);
      expect(
        videos.items.single.thumbnail?.path,
        '/contents/videos_screenshots/7.jpg',
      );
      expect(videos.hasMore, isTrue);
    },
  );
}
