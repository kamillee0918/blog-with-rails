require "test_helper"

class PostsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @post = posts(:one)
    @admin = admins(:one)
    # Mock admin login
    post login_url, params: { email: @admin.email, password: "password" }
    assert_response :redirect
  end

  test "should get index" do
    get posts_url
    assert_response :success
  end

  test "should get new" do
    get new_post_url
    assert_response :success
  end

  test "should create post" do
    assert_difference("Post.count") do
      post posts_url, params: { post: { published_at: @post.published_at, summary: @post.summary, title: "New Post", category: "Tech" } }
    end

    assert_redirected_to post_url(Post.last)
  end

  test "글쓰기 폼에서 언어와 번역 원문을 고를 수 있다" do
    get new_post_url

    assert_select "select[name='post[locale]'] option[value='ja']"
    assert_select "select[name='post[source_post_id]'] option[value='#{@post.id}']"
  end

  test "번역글을 만들면 언어와 원문이 저장되고 원문 slug 를 받는다" do
    assert_difference("Post.count") do
      post posts_url, params: { post: { title: "翻訳記事", category: "Tech", published_at: @post.published_at,
                                        locale: "ja", source_post_id: @post.id } }
    end

    translation = Post.last
    assert_equal "ja", translation.locale
    assert_equal @post, translation.source_post
    assert_equal @post.slug, translation.slug
  end

  test "should show post" do
    get post_url(@post)
    assert_response :success
  end

  # after_action 이 Cache-Control 을 직접 쓰면 Rails 가 커밋 시점에 넣는 기본값이
  # 적용되지 않는다. no-transform 만 남으면 캐시가 휴리스틱 신선도로 떨어져
  # 오래된 글일수록 재검증 없이 오래 캐시된다.
  test "public HTML keeps the conditional GET directives next to no-transform" do
    delete logout_url
    get post_url(@post)

    cache_control = response.headers["Cache-Control"]
    assert_includes cache_control, "no-transform"
    assert_includes cache_control, "must-revalidate"
    assert_includes cache_control, "private"
    assert_not_includes cache_control, "no-store"
  end

  test "admin HTML stays uncacheable" do
    get post_url(@post)
    assert_includes response.headers["Cache-Control"], "no-store"
  end

  # 페이지네이션된 relation 에 maximum(:updated_at) 을 쓰면 LIMIT/OFFSET 이 붙어
  # 2페이지부터 nil 이 되어 헤더가 사라졌다.
  test "paginated index is cacheable beyond the first page" do
    delete logout_url
    get posts_path(page: 2)

    assert_response :success
    assert_not_nil response.headers["ETag"]
  end

  # 조건부 GET 이 실제로 동작한다는 증거는 두 번째 요청이 304 를 받는 것뿐이다.
  # relation 을 그대로 etag 로 넘기면 published 스코프의 Time.current 가 to_sql 에
  # 박혀 매 요청 ETag 가 달라지고, 이 테스트가 실패한다.
  test "index answers 304 when nothing changed" do
    delete logout_url
    # ActionController::EtagWithFlash 가 flash 를 ETag 에 섞는다. 로그아웃 직후
    # 응답에는 "Logged out." 이 실려 있어 ETag 가 다를 수밖에 없으므로,
    # 여기서 한 번 소비시켜 flash 없는 상태에서 비교한다.
    get posts_url

    get posts_url
    assert_response :success
    etag = response.headers["ETag"]
    assert_not_nil etag, "ETag 헤더가 없다"

    get posts_url
    assert_equal etag, response.headers["ETag"],
                 "내용이 같은데 ETag 가 달라졌다 (validator 가 불안정)"

    get posts_url, headers: { "If-None-Match" => etag }
    assert_response :not_modified
  end

  # 위 테스트는 파라미터 없는 /posts 만 본다. 그 경로는 show_all 을 렌더하지 않아
  # 두 번째 렌더가 일어나지 않고, 그래서 아래 버그를 놓쳤다.
  # fresh_when 은 304 를 렌더하지만 액션을 중단하지 않는다. category/page 가 붙으면
  # 그 뒤의 render :show_all 이 두 번째 렌더가 되어 DoubleRenderError → 500 이 된다.
  # 즉 카테고리 페이지와 페이지네이션은 재방문자에게 전부 500 이었다.
  test "category listing answers 304 instead of raising DoubleRenderError" do
    delete logout_url
    get posts_url(category: posts(:one).category)

    get posts_url(category: posts(:one).category)
    assert_response :success
    etag = response.headers["ETag"]
    assert_not_nil etag, "ETag 헤더가 없다"

    get posts_url(category: posts(:one).category), headers: { "If-None-Match" => etag }
    assert_response :not_modified
  end

  # 카테고리는 경로형(/posts/category/PAST)과 쿼리형(?category=PAST) 두 입구가 같은
  # index 액션을 타고 둘 다 params[:category] 로 읽힌다. 위 테스트는 쿼리형만 보므로
  # 링크가 실제로 쓰는 경로형도 함께 확인한다.
  test "path-form category listing answers 304 instead of raising DoubleRenderError" do
    delete logout_url
    get category_posts_path(category: posts(:one).category)

    get category_posts_path(category: posts(:one).category)
    assert_response :success
    etag = response.headers["ETag"]
    assert_not_nil etag, "ETag 헤더가 없다"

    get category_posts_path(category: posts(:one).category), headers: { "If-None-Match" => etag }
    assert_response :not_modified
  end

  test "paginated listing answers 304 instead of raising DoubleRenderError" do
    delete logout_url
    get posts_url(page: 1)

    get posts_url(page: 1)
    assert_response :success
    etag = response.headers["ETag"]
    assert_not_nil etag, "ETag 헤더가 없다"

    get posts_url(page: 1), headers: { "If-None-Match" => etag }
    assert_response :not_modified
  end

  # 304 로 끊더라도 신선하지 않은 요청은 계속 목록을 렌더해야 한다.
  # assert_template 은 rails-controller-testing 젬이 있어야 쓸 수 있는데 이 앱에는 없다.
  # 대신 본문에 해당 카테고리 글이 실려 나오는지로 확인한다.
  test "category listing still renders the listing when the ETag does not match" do
    delete logout_url
    get posts_url(category: posts(:one).category), headers: { "If-None-Match" => "W/\"stale\"" }

    assert_response :success
    assert_match posts(:one).title, response.body
  end

  # === 프런트 페이지와 목록의 body 클래스 ===
  #
  # body.home 은 프런트 페이지 전용 전폭 레이아웃(site.css)을 켠다. URL 이 아니라 렌더된
  # 템플릿으로 정해야 한다 — 루트에 page 가 붙으면 목록(show_all)이 렌더되는데, 거기에
  # home 이 붙으면 목록 컨테이너의 최대 폭과 좌우 여백이 사라진다.

  test "루트는 프런트 페이지이고 body 에 home 이 붙는다" do
    delete logout_url
    get root_path

    assert_response :success
    assert_select "body.home"
  end

  test "루트에 page 가 붙으면 목록이 렌더되고 home 이 붙지 않는다" do
    delete logout_url

    get root_path(page: 1)
    assert_response :success
    assert_select "h1.ts-page__title", "Explore all posts"
    assert_select "body.home", false

    get posts_page_path(page: 1)
    assert_response :success
    assert_select "body.home", false
  end

  test "/posts 는 프런트 페이지이므로 home 이 붙는다" do
    delete logout_url
    get posts_path

    assert_response :success
    assert_select "body.home"
  end

  # === 존재하지 않는 카테고리 · 태그 · 연도 ===
  #
  # 이 셋은 열거 가능한 값이고 링크로만 도달한다. 매칭이 0건이라는 것은 잘못된 URL 을
  # 받았다는 뜻이므로 빈 목록 대신 404 를 낸다. 검색은 반대다 — 사용자가 자유롭게
  # 입력하는 값이라 "찾을 수 없습니다" 안내를 렌더한다(아래 검색 테스트 참고).

  test "존재하지 않는 카테고리는 404 다" do
    delete logout_url
    get category_posts_path(category: "NoSuchCategory")

    assert_response :not_found
  end

  test "존재하지 않는 카테고리는 쿼리형으로 와도 404 다" do
    delete logout_url
    get posts_path(category: "NoSuchCategory")

    assert_response :not_found
  end

  test "존재하지 않는 태그는 404 다" do
    delete logout_url
    get tag_posts_path(tag: "no-such-tag")

    assert_response :not_found
  end

  test "게시글이 없는 연도의 아카이브는 404 다" do
    delete logout_url
    get archive_posts_path(year: 2022)

    assert_response :not_found
  end

  test "글이 있는 카테고리 · 태그 · 연도는 그대로 200 이다" do
    delete logout_url
    post = posts(:one)
    post.tag_list = "archive-probe"

    get category_posts_path(category: post.category)
    assert_response :success

    get tag_posts_path(tag: "archive-probe")
    assert_response :success

    get archive_posts_path(year: post.published_at.year)
    assert_response :success
  end

  # ensure_listing_exists! 가 @posts.empty? 가 아니라 total_count 로 판정하는 이유다.
  # 분류는 있는데 페이지만 없는 경우를 "분류가 없다"로 착각해 404 를 내면 안 된다.
  test "글이 있는 태그는 범위를 넘는 페이지여도 404 가 아니다" do
    delete logout_url
    posts(:one).tag_list = "archive-probe, second-probe"

    get tag_posts_path(tag: "archive-probe", page: 99)
    assert_response :success
  end

  test "필터가 없는 목록은 404 로 바뀌지 않는다" do
    delete logout_url
    get posts_path

    assert_response :success
  end

  # post_scope 가 관리자 여부로 갈리므로, 미공개 글만 있는 카테고리는 방문자에게는
  # 없는 것과 같고 관리자에게는 보여야 한다.
  test "미공개 글만 있는 카테고리는 방문자에게 404, 관리자에게는 200 이다" do
    Post.create!(title: "Draft Only", published_at: 1.day.from_now, category: "DraftOnly")

    delete logout_url
    get category_posts_path(category: "DraftOnly")
    assert_response :not_found

    sign_in_as_admin
    get category_posts_path(category: "DraftOnly")
    assert_response :success
  end

  # === 검색 ===

  # 정식 검색 URL 은 경로형(/search/키워드)이다. 그런데 HTML 의 GET 폼은 입력을 항상
  # 쿼리스트링으로만 직렬화하므로 /search/?keyword=x 밖에 만들 수 없고, 그 형태에
  # 라우트가 없어 404 가 났다. 사이드바·검색결과·404 페이지의 검색창이 전부 그랬다.
  test "search accepts the query form a plain GET form produces" do
    get "/search", params: { keyword: "past" }

    assert_redirected_to search_path(keyword: "past")
  end

  test "search redirect encodes keywords that need it" do
    get "/search", params: { keyword: "build tools" }

    assert_redirected_to search_path(keyword: "build tools")
    assert_match "build%20tools", response.headers["Location"]
  end

  test "search redirect sends an empty keyword back to the listing" do
    get "/search", params: { keyword: "  " }

    assert_redirected_to posts_path
  end

  test "search redirect survives a missing keyword" do
    get "/search"

    assert_redirected_to posts_path
  end

  # 경로형은 그대로 동작해야 한다 — 기존 링크와 북마크가 여기에 걸려 있다.
  test "canonical search path still renders results" do
    get search_path(keyword: posts(:one).title.split.first)

    assert_response :success
  end

  # 결과가 0건일 때만 타는 분기에 order('COUNT(*) DESC') 가 있어, "찾을 수 없습니다"
  # 안내를 보여 주려던 자리가 정작 500 을 냈다. 결과가 있는 검색은 이 분기를 타지
  # 않으므로 오래 눈에 띄지 않았다.
  test "search with no results renders the empty state instead of raising" do
    get search_path(keyword: "zzzznomatchzzzz")

    assert_response :success
    assert_match "cannot find", response.body
  end

  # 기본 라우트는 마지막 점 뒤를 형식으로 떼어 "node.js" 를 "node" 로 검색했다.
  test "search keeps a keyword that contains a dot" do
    @post.update!(title: "Node.js streams")

    get search_path(keyword: "node.js")

    assert_equal "/search/node.js", path
    assert_response :success
    assert_select "title", /node\.js/
    assert_match "Node.js streams", response.body
  end

  test "search redirect keeps the dot in the keyword" do
    get "/search", params: { keyword: "node.js" }

    assert_redirected_to "/search/node.js"
  end

  test "tag listing accepts a tag name that contains a dot" do
    @post.update!(tag_list: "next.js")

    get tag_posts_path(tag: "next.js")

    assert_response :success
    assert_match @post.title, response.body
  end

  # 라우트만 고치면 폼이 엉뚱한 곳을 가리켜도 통과한다. 검색창이 실제로 살아 있는
  # 페이지들에서 폼의 action 이 그 라우트를 가리키는지까지 확인한다.
  test "every rendered search form posts to a route that exists" do
    delete logout_url

    { "상세 페이지(사이드바)" => post_url(posts(:one)),
      "검색 결과" => search_path(keyword: "past"),
      "목록" => posts_url }.each do |label, url|
      get url
      assert_response :success, label

      actions = response.body.scan(/<form[^>]*action="([^"]*search[^"]*)"/i).flatten.uniq
      assert_not_empty actions, "#{label}: 검색 폼이 없다"
      actions.each do |action|
        assert_equal search_query_path, action,
                     "#{label}: 폼이 #{action} 로 제출한다 — GET 폼은 쿼리스트링만 만들 수 있다"
      end
    end
  end

  test "index ETag changes once a post is edited" do
    delete logout_url
    get posts_url
    etag = response.headers["ETag"]

    travel 1.second do
      posts(:one).update!(title: "Edited after the first render")
    end

    get posts_url, headers: { "If-None-Match" => etag }
    assert_response :success
  end

  test "show renders a link to the post's category" do
    get post_url(@post)
    assert_select "a.ts-category-link[href=?]", category_posts_path(category: @post.category),
                  text: @post.category
  end

  # 글 하나에는 주소가 하나여야 한다. 대체 조회(슬러그 → id)는 옛 링크를 살리려고 남기되
  # 정식 주소로 영구 이동시킨다.
  test "show moves a slugged post requested by id to its slug" do
    get "/posts/#{@post.id}"

    assert_response :moved_permanently
    assert_redirected_to post_path(@post)
  end

  test "show moves an id with trailing text to the canonical path" do
    get "/posts/#{@post.id}-anything"

    assert_response :moved_permanently
    assert_redirected_to post_path(@post)
  end

  test "show answers a post without a slug on its id" do
    @post.update_column(:slug, "")

    get "/posts/#{@post.id}"

    assert_response :success
  end

  test "show declares its canonical url to visitors" do
    delete logout_url
    get post_path(@post)

    assert_response :success
    host = ENV["APP_HOST"].presence || "www.example.com"
    assert_select "link[rel=canonical][href=?]", "https://#{host}#{post_path(@post)}"
  end

  test "visitors are moved off a non-canonical url before the conditional GET" do
    delete logout_url
    get "/posts/#{@post.id}"

    assert_response :moved_permanently
    assert_nil response.headers["ETag"]
  end

  # 클립보드 스크립트가 이 훅으로 알림을 찾는다. 클래스만 있고 속성이 없으면
  # 복사는 되지만 "Copied!" 가 뜨지 않는다.
  test "show exposes the share notification hook" do
    get post_url(@post)
    assert_select "[data-share-notification]"
  end

  test "should get edit" do
    get edit_post_url(@post)
    assert_response :success
  end

  test "should update post" do
    patch post_url(@post), params: { post: { published_at: @post.published_at, summary: @post.summary, title: @post.title, category: "Updated Category" } }
    assert_redirected_to post_url(@post)
  end

  test "should destroy post" do
    assert_difference("Post.count", -1) do
      delete post_url(@post)
    end

    assert_redirected_to posts_url
  end

  test "관리자는 미공개(예약) 게시글을 볼 수 있다" do
    scheduled = Post.create!(title: "Scheduled Admin View", published_at: 1.day.from_now, category: "Test")

    get post_url(scheduled)
    assert_response :success
  end

  test "비로그인 방문자는 미공개(예약) 게시글에 접근할 수 없다" do
    delete logout_url
    scheduled = Post.create!(title: "Scheduled Post", published_at: 1.day.from_now, category: "Test")

    get post_url(scheduled)
    assert_response :not_found
  end

  test "비로그인 방문자의 사이드바에 미공개 게시글이 노출되지 않는다" do
    delete logout_url
    Post.create!(title: "Secret Upcoming Post", published_at: 1.day.from_now, category: "Test")
    visible = Post.create!(title: "Visible Post", published_at: 1.day.ago, category: "Test")

    get post_url(visible)
    assert_response :success
    assert_no_match(/Secret Upcoming Post/, response.body)
  end

  test "should filter by category" do
    get posts_url(category: "Tech")
    assert_response :success
    # The first post uses tts-entry__title, subsequent ones use ts-entry__title
    assert_select "h2", text: @post.title
  end

  # === 언어별 URL (/ja) ===
  def create_post(**attrs)
    Post.create!({ category: "Tech", published_at: 1.day.ago }.merge(attrs))
  end

  test "일본어 목록에는 일본어 글만, 한국어 목록에는 한국어 글만 나온다" do
    create_post(title: "日本語だけの記事", slug: "ja-only", locale: "ja")

    get "/ja"
    assert_response :success
    assert_includes response.body, "日本語だけの記事"
    assert_not_includes response.body, @post.title

    # root_url 은 쓰지 않는다. 통합 테스트의 URL 헬퍼는 직전 요청(/ja)의 url_options 를
    # 이어 받아 /ja 를 만든다.
    get "/"
    assert_response :success
    assert_not_includes response.body, "日本語だけの記事"
  end

  test "같은 slug 의 한국어 글과 일본어 번역은 각자의 주소에서 열린다" do
    translation = create_post(title: "翻訳された記事", locale: "ja", source_post: @post)
    assert_equal @post.slug, translation.slug

    get "/posts/#{@post.slug}"
    assert_response :success
    assert_includes response.body, @post.title
    assert_not_includes response.body, "翻訳された記事"

    get "/ja/posts/#{@post.slug}"
    assert_response :success
    assert_includes response.body, "翻訳された記事"
  end

  # 나중에 일본어판이 생기면 /ja/posts/x 가 그 글을 보여야 하므로 영구 이동(301)이 아니다.
  test "일본어판이 없는 글을 /ja 로 열면 한국어 주소로 302 이동한다" do
    get "/ja/posts/#{@post.slug}"

    assert_response :found
    assert_redirected_to "/posts/#{@post.slug}"
  end

  test "일본어로만 쓴 글을 /posts 로 열면 일본어 주소로 302 이동한다" do
    create_post(title: "日本語オリジナル", slug: "ja-original", locale: "ja")

    get "/posts/ja-original"

    assert_response :found
    assert_redirected_to "/ja/posts/ja-original"
  end

  test "다른 언어 글의 id 로 열어도 그 글의 정식 주소로 보낸다" do
    get "/ja/posts/#{@post.id}"

    assert_redirected_to "/posts/#{@post.slug}"
  end

  test "어느 언어에도 없는 글은 404 다" do
    get "/ja/posts/no-such-post"

    assert_response :not_found
  end

  test "수정 화면은 언어를 넘나들지 않는다" do
    get "/ja/posts/#{@post.slug}/edit"

    assert_response :not_found
  end

  test "태그 · 카테고리 · 아카이브 · 검색도 언어별로 나뉜다" do
    ja = create_post(title: "タグ付き記事", slug: "tagged-ja", locale: "ja", category: "JaOnly",
                     published_at: Time.zone.local(2024, 5, 1))
    ja.tag_list = "ja-only-tag"
    ko = create_post(title: "Korean Tagged", category: "KoOnly", published_at: Time.zone.local(2023, 5, 1))
    ko.tag_list = "ko-only-tag"

    get "/ja/posts/tag/ja-only-tag"
    assert_response :success
    assert_includes response.body, "タグ付き記事"
    get "/posts/tag/ja-only-tag"
    assert_response :not_found
    get "/ja/posts/tag/ko-only-tag"
    assert_response :not_found

    get "/ja/posts/category/JaOnly"
    assert_response :success
    get "/posts/category/JaOnly"
    assert_response :not_found

    get "/ja/posts/archive/2024"
    assert_response :success
    get "/ja/posts/archive/2023"
    assert_response :not_found

    get "/ja/search/ja-only"
    assert_includes response.body, "タグ付き記事"
    get "/search/ja-only"
    assert_not_includes response.body, "タグ付き記事"
  end

  test "/ja 의 검색폼은 언어를 지킨 채 경로형으로 넘긴다" do
    get "/ja/search", params: { keyword: "rails" }

    assert_redirected_to "/ja/search/rails"
  end

  test "/ja 페이지의 링크와 검색폼은 /ja 를 이어 받는다" do
    create_post(title: "リンク確認", slug: "link-check", locale: "ja")

    get "/ja"

    assert_select "a[href='/ja/posts/link-check']"
    assert_select "a[href='/ja']"
    assert_select "form[action='/ja/search']"
  end

  # default_url_options 의 locale: "ja" 는 locale 세그먼트가 없는 Active Storage 경로에
  # ?locale=ja 로 붙는다. 그러면 같은 표지가 언어마다 다른 URL 이 되어 CDN 캐시가 갈리므로
  # ImageHelper 가 지운다.
  test "/ja 페이지의 표지 이미지 주소에는 locale 이 붙지 않는다" do
    ja = create_post(title: "表紙のある記事", slug: "with-cover", locale: "ja")
    ja.cover_image.attach(io: file_fixture("test_image.png").open, filename: "test_image.png", content_type: "image/png")

    get "/ja/posts/with-cover"

    assert_response :success
    assert_match %r{/rails/active_storage/}, response.body
    assert_no_match(/locale=/, response.body, "언어 스코프 밖 경로(Active Storage, 로그아웃)에 ?locale=ja 가 붙었다")
  end

  test "/ja 에서 새 글을 쓰면 언어가 일본어로 골라져 있고, 저장 후 /ja 주소로 간다" do
    get "/ja/posts/new"
    assert_select "select[name='post[locale]'] option[selected][value='ja']"

    post "/ja/posts", params: { post: { title: "新しい記事", slug: "new-ja", category: "Tech",
                                        published_at: Time.current, locale: "ja" } }

    assert_redirected_to "/ja/posts/new-ja"
  end

  # 언어는 경로의 /ja 로만 정한다. 쿼리스트링을 받으면 같은 내용에 주소가 하나 더 생기고,
  # 없는 언어(fr)는 I18n::InvalidLocale 로 500 이 된다.
  test "쿼리스트링의 locale 은 언어를 바꾸지 않는다" do
    create_post(title: "クエリでは出ない", slug: "query-ja", locale: "ja")

    get "/posts", params: { locale: "ja" }
    assert_response :success
    assert_not_includes response.body, "クエリでは出ない"

    # /404 를 직접 열면 200 이다(errors_controller_test). 여기서 보는 것은 500 이 아니라는 것.
    get "/404", params: { locale: "fr" }
    assert_response :success
  end

  # === 화면 언어 · 언어 전환 · hreflang ===
  def canonical_host
    "https://#{ENV["APP_HOST"].presence || "www.example.com"}"
  end

  test "/ja 는 lang · 사이트 제목 · 기본 설명문이 일본어다" do
    get "/"
    assert_select "html[lang=?]", "ko"
    assert_select "title", text: /Kamil Lee의 개발 일기/

    get "/ja"
    assert_select "html[lang=?]", "ja"
    assert_select "title", text: /Kamil Leeの開発日記/
    assert_select "meta[name=description][content=?]", I18n.t("site.description", locale: :ja)
  end

  test "/ja 의 빈 목록 안내는 일본어다" do
    get "/ja"

    assert_select "h2", text: "記事はありません"
    assert_includes response.body, "最初の記事を書いて、ブログを始めてみましょう！"
    assert_select "a", text: "記事を書く"
  end

  test "홈은 / 와 /ja 를 서로의 언어판으로 알린다" do
    get "/ja"

    assert_select "link[rel=alternate][hreflang=ko][href=?]", "#{canonical_host}/"
    assert_select "link[rel=alternate][hreflang=ja][href=?]", "#{canonical_host}/ja"
    assert_select "link[rel=alternate][hreflang=x-default][href=?]", "#{canonical_host}/"
  end

  test "번역이 없는 글은 hreflang 이 없고, 전환 링크는 상대 언어 홈으로 간다" do
    get "/posts/#{@post.slug}"

    assert_select "link[rel=alternate][hreflang]", 0
    assert_select "a[hreflang=ja][href=?]", "/ja", minimum: 1, text: "日本語"
  end

  test "번역이 있으면 두 언어판이 hreflang 과 전환 링크로 서로를 가리킨다" do
    create_post(title: "翻訳された記事", locale: "ja", source_post: @post)
    ko_url = "#{canonical_host}/posts/#{@post.slug}"
    ja_url = "#{canonical_host}/ja/posts/#{@post.slug}"

    [ "/posts/#{@post.slug}", "/ja/posts/#{@post.slug}" ].each do |path|
      get path
      assert_select "link[rel=alternate][hreflang=ko][href=?]", ko_url
      assert_select "link[rel=alternate][hreflang=ja][href=?]", ja_url
      assert_select "link[rel=alternate][hreflang=x-default][href=?]", ko_url
    end

    get "/posts/#{@post.slug}"
    assert_select "a[hreflang=ja][href=?]", "/ja/posts/#{@post.slug}", minimum: 1
    get "/ja/posts/#{@post.slug}"
    assert_select "a[hreflang=ko][href=?]", "/posts/#{@post.slug}", minimum: 1, text: "한국어"
  end

  # 공개 시각이 지나는 순간에는 어느 레코드도 바뀌지 않는다. ETag 에 상대 언어판이 들어
  # 있어야 304 로 옛 화면(링크 없음)이 남지 않는다.
  test "예약 공개된 번역은 공개 시각이 지나야 방문자에게 연결되고, 그때 ETag 가 바뀐다" do
    delete logout_url
    create_post(title: "予約翻訳", locale: "ja", source_post: @post, published_at: 1.day.from_now)

    get "/posts/#{@post.slug}"
    assert_response :success
    assert_select "link[rel=alternate][hreflang]", 0
    assert_select "a[hreflang=ja][href=?]", "/ja", minimum: 1
    etag = response.headers["ETag"]

    travel 2.days do
      get "/posts/#{@post.slug}", headers: { "If-None-Match" => etag }

      assert_response :success
      assert_select "link[rel=alternate][hreflang=ja]"
      assert_select "a[hreflang=ja][href=?]", "/ja/posts/#{@post.slug}", minimum: 1
    end
  end

  # 원문을 고쳐도 번역 레코드는 그대로다(touch 는 번역 → 원문 방향뿐).
  test "원문의 slug 가 바뀌면 번역 페이지의 ETag 와 전환 링크가 바뀐다" do
    delete logout_url
    create_post(title: "翻訳", locale: "ja", source_post: @post)

    get "/ja/posts/my-string"
    assert_response :success
    etag = response.headers["ETag"]

    @post.update!(slug: "renamed-source")

    get "/ja/posts/my-string", headers: { "If-None-Match" => etag }
    assert_response :success
    assert_select "a[hreflang=ko][href=?]", "/posts/renamed-source", minimum: 1
  end
end
