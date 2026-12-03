require "test_helper"

class PostTest < ActiveSupport::TestCase
  # === Validation Tests ===
  test "should not save post without title" do
    post = Post.new(published_at: Time.current, category: "Test")
    assert_not post.save, "Saved the post without a title"
  end

  test "should not save post without category" do
    post = Post.new(title: "No Category", published_at: Time.current)
    assert_not post.save, "Saved the post without a category"
  end

  test "should not save post without published_at" do
    post = Post.new(title: "No Date", category: "Test")
    assert_not post.save, "Saved the post without published_at"
  end

  # === Slug Generation Tests ===
  test "should generate slug from english title" do
    post = Post.create!(title: "Hello World", published_at: Time.current, category: "Test")
    assert_equal "hello-world", post.slug
  end

  test "should not generate slug from korean title" do
    post = Post.create!(title: "안녕하세요", published_at: Time.current, category: "Test")
    assert_nil post.slug, "Korean title should have nil slug"
  end

  test "should preserve manually set slug" do
    post = Post.create!(title: "Some Title", slug: "custom-slug", published_at: Time.current, category: "Test")
    assert_equal "custom-slug", post.slug
  end

  # === to_param Tests ===
  test "to_param returns slug when present" do
    post = Post.create!(title: "English Title", published_at: Time.current, category: "Test")
    assert_equal "english-title", post.to_param
  end

  test "to_param returns id when slug is nil" do
    post = Post.create!(title: "한국어 제목", published_at: Time.current, category: "Test")
    assert_equal post.id.to_s, post.to_param
  end

  # === find_by_slug_or_id Tests ===
  test "find_by_slug_or_id finds by slug" do
    post = Post.create!(title: "Find Me", published_at: Time.current, category: "Test")
    found = Post.find_by_slug_or_id("find-me")
    assert_equal post, found
  end

  test "find_by_slug_or_id finds by id" do
    post = Post.create!(title: "한국어", published_at: Time.current, category: "Test")
    found = Post.find_by_slug_or_id(post.id)
    assert_equal post, found
  end

  test "find_by_slug_or_id! raises when not found" do
    assert_raises(ActiveRecord::RecordNotFound) do
      Post.find_by_slug_or_id!("non-existent")
    end
  end

  # === Scope Tests ===
  test "search scope finds by title" do
    post = Post.create!(title: "Unique Searchable Title", published_at: Time.current, category: "Test")
    results = Post.search("Searchable")
    assert_includes results, post
  end

  test "search scope returns none for blank query" do
    Post.create!(title: "Some Post", published_at: Time.current, category: "Test")
    results = Post.search("")
    assert_empty results
  end

  test "by_year scope filters by year" do
    post_2024 = Post.create!(title: "Post 2024", published_at: Time.new(2024, 6, 1), category: "Test")
    post_2025 = Post.create!(title: "Post 2025", published_at: Time.new(2025, 6, 1), category: "Test")

    results = Post.by_year(2024)
    assert_includes results, post_2024
    assert_not_includes results, post_2025
  end

  # === Instance Method Tests ===
  test "previous_post returns earlier post" do
    # 과거 날짜를 사용 (.published 스코프가 미래 게시글을 제외하므로)
    older = Post.create!(title: "Older Nav", published_at: 3.days.ago, category: "Test")
    newer = Post.create!(title: "Newer Nav", published_at: 2.days.ago, category: "Test")

    assert_equal older, newer.previous_post
  end

  test "next_post returns later post" do
    # 과거 날짜를 사용 (.published 스코프가 미래 게시글을 제외하므로)
    older = Post.create!(title: "Older Nav2", published_at: 4.days.ago, category: "Test")
    newer = Post.create!(title: "Newer Nav2", published_at: 3.days.ago, category: "Test")

    assert_equal newer, older.next_post
  end

  test "recommended_posts returns posts with matching tags" do
    ruby_tag = Tag.create!(name: "ruby")
    rails_tag = Tag.create!(name: "rails")
    python_tag = Tag.create!(name: "python")
    js_tag = Tag.create!(name: "javascript")

    post1 = Post.create!(title: "Post 1", published_at: Time.current, category: "Test")
    post1.tags << ruby_tag << rails_tag
    post2 = Post.create!(title: "Post 2", published_at: Time.current, category: "Test")
    post2.tags << ruby_tag << python_tag
    post3 = Post.create!(title: "Post 3", published_at: Time.current, category: "Test")
    post3.tags << js_tag

    recommended = post1.recommended_posts
    assert_includes recommended, post2
    assert_not_includes recommended, post3
  end

  test "recommended_posts returns empty when no tags" do
    post = Post.create!(title: "No Tags", published_at: Time.current, category: "Test")
    assert_empty post.recommended_posts
  end

  test "tag_list getter returns comma-separated names" do
    post = Post.create!(title: "Tagged", published_at: Time.current, category: "Test")
    post.tags << Tag.create!(name: "ruby") << Tag.create!(name: "rails")
    assert_equal "ruby, rails", post.tag_list
  end

  test "tag_list setter creates and assigns tags" do
    post = Post.create!(title: "Tagged2", published_at: Time.current, category: "Test")
    post.tag_list = "ruby, rails, ruby"
    assert_equal 2, post.tags.count
    assert_equal %w[ruby rails], post.tags.pluck(:name).sort_by { |n| %w[ruby rails].index(n) }
  end

  # HABTM 할당은 posts_tags 만 바꾸므로 태그만 수정하면 posts.updated_at 이 그대로다.
  # 그러면 ETag/cache_version 이 바뀌지 않아 독자가 옛 태그를 계속 보게 된다.
  test "changing the tag list touches the post so caches revalidate" do
    post = Post.create!(title: "Retagged", published_at: Time.current, category: "Test")
    post.update!(tag_list: "ruby, rails")
    before = post.reload.updated_at

    travel 1.second do
      post.update!(tag_list: "ruby, rails, hotwire")
    end

    assert_operator post.reload.updated_at, :>, before
  end

  test "reassigning the same tags leaves updated_at alone" do
    post = Post.create!(title: "Same tags", published_at: Time.current, category: "Test")
    post.update!(tag_list: "ruby, rails")
    before = post.reload.updated_at

    travel 1.second do
      post.update!(tag_list: "rails, ruby")
    end

    assert_equal before, post.reload.updated_at
  end

  # 인코딩 정규식보다 디코딩 정규식이 넓어, 저장 시 인코딩되지 않은 코드 블록이
  # 렌더 시점에는 매칭되는 경우가 있다. 예전에는 strict_decode64 가 ArgumentError 를
  # 던져 해당 게시글이 모든 방문자에게 500 이 됐다.
  test "rendered_content survives a code block that is not valid Base64" do
    post = Post.create!(title: "Broken block", published_at: Time.current, category: "Test",
                        content: "<pre><code>BASE64:abc</code></pre>")

    rendered = nil
    assert_nothing_raised { rendered = post.rendered_content }
    assert_includes rendered.to_s, "BASE64:abc"
  end

  test "rendered_content still decodes a well-formed code block" do
    encoded = Base64.strict_encode64("puts &lt;%= 1 %&gt;")
    post = Post.create!(title: "Good block", published_at: Time.current, category: "Test",
                        content: "<pre><code>BASE64:#{encoded}</code></pre>")

    assert_includes post.rendered_content.to_s, "puts &lt;%= 1 %&gt;"
  end

  test "read_time returns minimum 1 min for empty content" do
    post = Post.create!(title: "Empty", published_at: Time.current, category: "Test")
    assert_equal "1 min read", post.read_time
  end

  test "word_count is stored on save so read_time never parses the body" do
    post = Post.create!(title: "Counted", published_at: Time.current, category: "Test",
                        content: "<div>#{Array.new(360) { 'word' }.join(' ')}</div>")

    assert_equal 360, post.reload.word_count
    assert_equal "2 min read", post.read_time
  end

  test "word_count follows edits to the body" do
    post = Post.create!(title: "Recount", published_at: Time.current, category: "Test",
                        content: "<div>one two three</div>")
    assert_equal 3, post.reload.word_count

    post.update!(content: "<div>#{Array.new(200) { 'word' }.join(' ')}</div>")
    assert_equal 200, post.reload.word_count
  end

  # 목록 카드가 본문을 건드리지 않아야 listing_scope 에서 rich text 를 뺀 의미가 있다.
  test "read_time does not load the rich text association" do
    Post.create!(title: "No body load", published_at: Time.current, category: "Test",
                 content: "<div>one two three</div>")
    post = Post.where(title: "No body load").first

    post.read_time

    assert_not post.association(:rich_text_content).loaded?
  end

  test "published scope excludes future posts" do
    past = Post.create!(title: "Past", published_at: 1.day.ago, category: "Test")
    future = Post.create!(title: "Future", published_at: 1.day.from_now, category: "Test")

    results = Post.published
    assert_includes results, past
    assert_not_includes results, future
  end

  test "previous_post excludes unpublished future posts" do
    past = Post.create!(title: "Past Nav", published_at: 5.days.ago, category: "Test")
    current = Post.create!(title: "Current Nav", published_at: 3.days.ago, category: "Test")
    future = Post.create!(title: "Future Nav", published_at: 1.day.from_now, category: "Test")

    # future post should not appear as next_post for current
    assert_nil current.next_post || (current.next_post != future ? nil : current.next_post)
  end

  test "recommended_posts excludes unpublished posts" do
    shared = Tag.create!(name: "shared-topic")
    base = Post.create!(title: "Rec Base", published_at: 2.days.ago, category: "Test")
    base.tags << shared
    future = Post.create!(title: "Rec Future", published_at: 1.day.from_now, category: "Test")
    future.tags << shared

    assert_not_includes base.recommended_posts, future
  end

  test "find_by_slug_or_id respects the current scope" do
    future = Post.create!(title: "Scoped Future", published_at: 1.day.from_now, category: "Test")

    assert_equal future, Post.find_by_slug_or_id("scoped-future")
    assert_nil Post.published.find_by_slug_or_id("scoped-future")
  end

  # === Active Storage variant Tests ===
  # 이미지 백엔드 젬(ruby-vips) 누락 같은 회귀는 정적 분석으로 잡히지 않으므로
  # 실제로 variant를 생성해 확인한다.
  test "cover_image variant를 실제로 생성할 수 있다" do
    post = Post.create!(title: "With Cover", published_at: Time.current, category: "Test")
    post.cover_image.attach(
      io: file_fixture("test_image.png").open,
      filename: "test_image.png",
      content_type: "image/png"
    )

    processed = post.cover_image.variant(resize_to_limit: [ 32, 32 ], format: :webp).processed

    assert_operator processed.image.blob.byte_size, :>, 0
  end

  test "by_tag scope finds posts by normalized tag" do
    tag = Tag.create!(name: "ruby")
    post = Post.create!(title: "Ruby Post", published_at: Time.current, category: "Test")
    post.tags << tag

    results = Post.by_tag("Ruby")
    assert_includes results, post
  end

  # 목록은 listing_scope(includes(:tags) + with_attached_cover_image) 위에 distinct 스코프를
  # 얹고, 페이지 수와 404 판정은 Kaminari 의 total_count 로 한다. 태그 두 개가 함께 걸리는
  # 글은 조인 결과에 두 줄로 나오므로, count 쿼리가 distinct 를 잃으면 두 번 세어진다.
  # Kaminari 1.3 이 total_count 의 eager_load/preload 처리를 바꿨기 때문에 고정해 둔다.
  test "태그 여러 개가 걸리는 글도 total_count 에서 한 번만 센다" do
    post = Post.create!(title: "Count Probe", published_at: 1.day.ago, category: "Test")
    post.tag_list = "count-probe-a, count-probe-b"

    listing = Post.published.includes(:tags).with_attached_cover_image

    assert_equal 1, listing.search("count-probe").page(1).total_count
    assert_equal 1, listing.by_tag("count-probe-a").page(1).total_count
  end

  # === 언어 · 번역 Tests ===
  def create_post(**attrs)
    Post.create!({ category: "Test", published_at: 1.day.ago }.merge(attrs))
  end

  test "언어를 고르지 않은 글은 한국어다" do
    assert_equal "ko", create_post(title: "Default Locale").locale
  end

  test "정해진 언어가 아니면 저장하지 않는다" do
    post = Post.new(title: "Unknown Locale", category: "Test", published_at: Time.current, locale: "en")

    assert_not post.valid?
    assert post.errors.of_kind?(:locale, :inclusion)
  end

  test "같은 slug 를 언어마다 하나씩 쓸 수 있다" do
    create_post(title: "Shared Slug")
    ja = create_post(title: "共有スラッグ", slug: "shared-slug", locale: "ja")

    assert_equal "shared-slug", ja.slug
  end

  test "같은 언어 안에서는 slug 가 겹치면 저장하지 않는다" do
    create_post(title: "Taken Slug")
    duplicate = Post.new(title: "Another", slug: "taken-slug", category: "Test", published_at: Time.current)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:slug, :taken)
  end

  test "일본어 제목만으로는 slug 가 생기지 않는다" do
    assert_nil create_post(title: "日本語のタイトル", locale: "ja").slug
  end

  test "번역글은 slug 를 비워 두면 원문 slug 를 받는다" do
    source = create_post(title: "Source For Slug")
    translation = create_post(title: "翻訳", locale: "ja", source_post: source)

    assert_equal "source-for-slug", translation.slug
  end

  test "번역글은 원문과 언어가 같으면 저장하지 않는다" do
    source = create_post(title: "Same Locale Source")
    post = Post.new(title: "Same Locale", category: "Test", published_at: Time.current, source_post: source)

    assert_not post.valid?
    assert_includes post.errors[:source_post], "원문과 언어가 같습니다"
  end

  test "번역글을 원문으로 삼을 수 없다" do
    source = create_post(title: "Chain Source")
    translation = create_post(title: "連鎖", locale: "ja", source_post: source)
    post = Post.new(title: "Chain Ko", category: "Test", published_at: Time.current, source_post: translation)

    assert_not post.valid?
    assert_includes post.errors[:source_post], "번역글은 원문이 될 수 없습니다"
  end

  test "원문 하나에 같은 언어 번역은 하나뿐이다" do
    source = create_post(title: "One Translation")
    create_post(title: "最初", locale: "ja", source_post: source)
    second = Post.new(title: "二番目", category: "Test", published_at: Time.current, locale: "ja", source_post: source)

    assert_not second.valid?
    assert second.errors.of_kind?(:locale, :taken)
  end

  test "번역글이 딸린 글은 다른 글의 번역글이 될 수 없다" do
    original = create_post(title: "Has Translation")
    create_post(title: "翻訳あり", locale: "ja", source_post: original)
    other = create_post(title: "別の原文", locale: "ja")

    original.source_post = other

    assert_not original.valid?
    assert_includes original.errors[:source_post], "번역글이 딸린 글은 다른 글의 번역글이 될 수 없습니다"
  end

  test "자기 자신을 원문으로 지정할 수 없다" do
    post = create_post(title: "Self Source")
    post.source_post_id = post.id

    assert_not post.valid?
    assert_includes post.errors[:source_post], "자기 자신을 원문으로 지정할 수 없습니다"
  end

  # 원문 페이지는 stale?(@post) 로 ETag 를 만든다. 번역글이 생겨도 원문 레코드가
  # 그대로면 304 가 나가 언어 전환 링크가 영영 나타나지 않는다.
  test "번역글을 저장하면 원문의 updated_at 이 바뀐다" do
    source = create_post(title: "Touched Source")
    before = source.updated_at

    travel 1.second do
      create_post(title: "触る", locale: "ja", source_post: source)
    end

    assert_operator source.reload.updated_at, :>, before
  end

  test "원문을 지우면 번역글은 독립 글로 남는다" do
    source = create_post(title: "Removed Source")
    translation = create_post(title: "残る", locale: "ja", source_post: source)

    source.destroy!

    assert_nil translation.reload.source_post_id
  end

  # 일본어 글을 먼저 만들어, 정렬 없는 find_by 라면 먼저 들어간 일본어 글이 나오게 한다.
  test "slug 가 같은 ko/ja 글이 있으면 언어를 거르지 않은 조회는 한국어 글을 고른다" do
    ja = create_post(title: "先に書いた日本語", slug: "shared-lookup", locale: "ja")
    ko = create_post(title: "Shared Lookup")

    assert_equal ko, Post.find_by_slug_or_id("shared-lookup")
    assert_equal ja, Post.where(locale: "ja").find_by_slug_or_id("shared-lookup")
  end

  test "일본어 글은 공백과 코드 블록을 뺀 글자 수를 센다" do
    encoded = Base64.strict_encode64("puts 'hello'")
    post = create_post(title: "文字数", locale: "ja",
                       content: "<p>日本語の 文章です。</p><pre><code>BASE64:#{encoded}</code></pre>")

    assert_equal 9, post.reload.word_count
  end

  test "일본어 글의 읽기 시간은 분당 글자 수로 계산한다" do
    post = create_post(title: "読む時間", locale: "ja", content: "<p>#{'あ' * 1200}</p>")

    assert_equal 1200, post.reload.word_count
    assert_equal "3 min read", post.read_time
  end

  test "한국어 글은 URL 에 언어 접두사가 없고 일본어 글은 ja 다" do
    assert_nil create_post(title: "Korean Url").url_locale
    assert_equal "ja", create_post(title: "日本語のURL", locale: "ja").url_locale
  end

  test "이전 · 다음 글은 같은 언어 안에서만 고른다" do
    older_ja = create_post(title: "古い記事", locale: "ja", published_at: 3.days.ago)
    middle_ko = create_post(title: "Middle Korean", published_at: 2.days.ago)
    newer_ja = create_post(title: "新しい記事", locale: "ja", published_at: 1.day.ago)

    assert_equal older_ja, newer_ja.previous_post
    assert_equal newer_ja, older_ja.next_post
    assert_not_equal older_ja, middle_ko.previous_post
    assert_not_equal newer_ja, middle_ko.next_post
  end

  test "추천 글은 같은 언어 안에서만 고른다" do
    ko = create_post(title: "Recommend Source")
    ko.tag_list = "shared-recommend"
    ja = create_post(title: "おすすめ", locale: "ja")
    ja.tag_list = "shared-recommend"
    other_ko = create_post(title: "Recommend Other")
    other_ko.tag_list = "shared-recommend"

    assert_equal [ other_ko ], ko.recommended_posts.to_a
    assert_empty ja.recommended_posts.to_a
  end

  test "counterpart 는 원문에서 번역을, 번역에서 원문을 찾는다" do
    ko = create_post(title: "Counterpart Source")
    ja = create_post(title: "対の記事", locale: "ja", source_post: ko)

    assert_equal ja, ko.counterpart(:ja)
    assert_equal ko, ja.counterpart(:ko)
    assert_nil ko.counterpart(:ko)
  end

  test "counterpart 는 넘겨받은 범위 밖의 글(예약 공개 번역)을 돌려주지 않는다" do
    ko = create_post(title: "Scheduled Counterpart")
    create_post(title: "予約", locale: "ja", source_post: ko, published_at: 1.day.from_now)

    assert_nil ko.counterpart(:ja, scope: Post.published)
    assert_not_nil ko.counterpart(:ja)
  end

  test "원문이 지워진 번역은 상대 언어판이 없다" do
    ko = create_post(title: "Deleted Source")
    ja = create_post(title: "残った翻訳", locale: "ja", source_post: ko)
    ko.destroy!

    assert_nil ja.reload.counterpart(:ko)
  end
end
