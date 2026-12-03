class PostsController < ApplicationController
  before_action :authenticate_admin!, only: %i[ new create edit update destroy ]
  before_action :set_post, only: %i[ show edit update destroy ]

  # GET /posts
  def index
    @posts = listing_scope.order(published_at: :desc)

    if params[:category].present?
      @category = params[:category]
      @posts = @posts.by_category(@category)
    end

    @posts = @posts.page(params[:page]).per(10)

    # 카테고리를 걸었는데 0건이면 없는 카테고리다. 필터가 없는 목록은 비어 있어도
    # 정상이므로 걸러야 할 때만 본다.
    ensure_listing_exists! if @category.present?

    if admin_signed_in?
      set_no_cache_headers
    else
      # relation 을 그대로 etag 로 넘기면 안 된다. Relation#cache_key 는 to_sql 의
      # 다이제스트를 포함하는데, published 스코프가 문자열 조건이라 Time.current 가
      # SQL 에 마이크로초까지 리터럴로 박힌다. 그러면 내용이 그대로여도 요청마다
      # ETag 가 달라져 304 가 영영 나오지 않는다.
      # cache_version(레코드 수 + 최신 updated_at)과 응답을 가르는 파라미터만 쓴다.
      # last_modified 는 함께 보내지 않는다. 두 검증자를 모두 주면 둘 다 일치해야
      # 304 가 되는데, 페이지네이션된 relation 의 maximum(:updated_at)은 LIMIT/OFFSET
      # 때문에 2페이지부터 nil 이라 헤더가 빠진다.
      #
      # fresh_when 이 아니라 stale? 을 쓰는 이유는 아래 render 때문이다. 둘 다 신선하면
      # 304 를 렌더하지만 액션을 중단하지는 않는다. category/page 가 붙은 요청은 그
      # 뒤에서 show_all 을 한 번 더 렌더하게 되어 DoubleRenderError 로 500 이 났다.
      # 파라미터 없는 /posts 는 두 번째 렌더가 없어 멀쩡했고, 그래서 오래 눈에 띄지 않았다.
      #
      # 언어(/ja)도 응답을 가르는 값이라 함께 넣는다.
      return unless stale?(etag: [ @posts.cache_version, I18n.locale, params[:category], params[:page] ])
    end

    # 페이지 파라미터가 있거나(1페이지 포함) 카테고리가 있으면 show_all 레이아웃으로 표시
    if params[:page].present? || @category.present?
      render :show_all
    end
  end

  # GET /search/:keyword
  def search
    @query = params[:keyword]
    @posts = listing_scope.search(@query).recent.page(params[:page]).per(8)
    render :show_all
  end

  # GET /search?keyword=...
  # 폼이 만들 수 있는 유일한 형태를 정식 경로형으로 넘긴다. 렌더가 아니라 리다이렉트인
  # 이유는 같은 결과에 URL 이 두 개 생기지 않게 하기 위해서다.
  def search_redirect
    keyword = params[:keyword].to_s.strip
    return redirect_to(posts_path) if keyword.blank?

    redirect_to search_path(keyword: keyword)
  end

  # GET /posts/archive/:year
  def archive
    @year = params[:year].to_i
    @posts = listing_scope.by_year(@year).recent.page(params[:page]).per(8)
    ensure_listing_exists!
    render :show_all
  end

  # GET /posts/tag/:tag
  def tag
    @tag = params[:tag]
    @posts = listing_scope.by_tag(@tag).recent.page(params[:page]).per(8)
    ensure_listing_exists!
    render :show_all
  end

  # GET /posts/:id
  def show
    # 글 하나에 주소가 여럿 생기지 않게 한다. find_by_slug_or_id 는 슬러그가 아니면 id 로도
    # 찾고, find_by(id:) 가 "1-anything" 을 1 로 형변환하므로 /posts/1-anything 이나
    # 슬러그 있는 글의 /posts/12 도 같은 글을 200 으로 내놓았다. 대체 조회는 옛 링크를
    # 살리려고 그대로 두고, 정식 주소(to_param)가 아니면 영구 이동으로 보낸다.
    return redirect_to(post_path(@post), status: :moved_permanently) if params[:id] != @post.to_param

    # 같은 글의 다른 언어판 — 언어 전환 링크와 hreflang 이 가리킨다. 방문자에게 보이는 글만
    # 고르므로 예약 공개된 번역은 공개 시각이 지나야 나타난다.
    @counterpart = @post.counterpart(helpers.other_locale, scope: visible_posts)

    if admin_signed_in?
      set_no_cache_headers
    else
      # ETag 에 상대 언어판도 넣는다. 원문 페이지는 번역이 저장될 때 touch 로 바뀌지만,
      # 번역 페이지는 원문 slug 가 바뀌어도 그대로이고, 예약 번역이 공개되는 순간에는
      # 어느 레코드도 바뀌지 않는다. 그대로 두면 304 로 옛 전환 링크와 hreflang 이 남는다.
      # (배열이면 last_modified 는 Enumerable#maximum(:updated_at) 으로 계산된다)
      return unless stale?([ @post, @counterpart ].compact)
    end

    @recent_posts = post_scope.recent.limit(5)
    @archives = post_scope.yearly_archive_counts
    @caption = @post.cover_image_caption

    # 이전/다음 게시글 (published_at 기준)
    @prev_post = @post.previous_post
    @next_post = @post.next_post

    # 추천 게시글: 같은 태그를 가진 게시글 (최대 3개)
    @recommended_posts = @post.recommended_posts(limit: 3)
  end

  # GET /posts/new
  def new
    @post = Post.new(locale: I18n.locale.to_s)
  end

  # GET /posts/1/edit
  def edit
  end

  # POST /posts
  def create
    @post = Post.new(post_params)

    if @post.save
      redirect_to post_path(@post, locale: @post.url_locale), notice: "Post was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /posts/:id
  def update
    if @post.update(post_params)
      redirect_to post_path(@post, locale: @post.url_locale), notice: "Post was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /posts/:id
  def destroy
    @post.destroy!
    redirect_to posts_path, notice: "Post was successfully destroyed.", status: :see_other
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    # slug 또는 id로 Post 조회 (영어 제목은 slug, 한국어 제목은 id)
    #
    # 요청한 언어에 없는 글이면, 글 보기(show)에 한해 그 글이 있는 언어의 주소로 보낸다.
    # /ja/posts/x 에 일본어판이 없으면 /posts/x 로, 일본어로만 쓴 글을 /posts/y 로 열면
    # /ja/posts/y 로 간다. 302 인 이유는 나중에 그 언어판이 생기면 원래 주소가 그 글을
    # 보여야 하기 때문이다 — 301 이면 브라우저와 검색엔진이 이동을 영구로 기억한다.
    # 수정·삭제는 언어를 넘나들지 않는다(관리자는 /ja/posts/x/edit 처럼 글의 언어로 연다).
    def set_post
      @post = post_scope.find_by_slug_or_id(params[:id])
      return if @post

      other = action_name == "show" && visible_posts.find_by_slug_or_id(params[:id])
      raise ActiveRecord::RecordNotFound, "Couldn't find Post" unless other

      redirect_to post_path(other, locale: other.url_locale)
    end

    # 미공개(예약) 게시글은 관리자에게만 보인다. 언어는 거르지 않는다 — 다른 언어의 글을
    # 찾아 그 주소로 보낼 때만 쓴다. 목록·글 조회는 언어까지 거른 post_scope 를 쓴다.
    def visible_posts
      admin_signed_in? ? Post.all : Post.published
    end

    # 지금 요청의 언어(/ja 면 일본어)에 속한, 이 방문자에게 보이는 글.
    # 목록·검색·아카이브·태그·글 조회·사이드바가 모두 이것을 거치므로 언어가 여기서 한 번에 나뉜다.
    def post_scope
      visible_posts.where(locale: I18n.locale.to_s)
    end

    # 카테고리·태그·연도는 열거 가능한 값이고 링크로만 도달한다. 매칭이 0건이라는 것은
    # 그런 분류가 없다는 뜻이므로, 빈 목록을 200 으로 내놓는 대신 404 로 답한다.
    # 검색은 반대다 — 사용자가 자유롭게 입력하는 값이라 "찾을 수 없습니다" 안내를 렌더한다.
    #
    # 판정에 total_count 를 쓰는 이유는 페이지네이션 이전의 전체 건수이기 때문이다.
    # @posts.empty? 로 보면 태그는 있는데 page=99 인 경우까지 404 가 되어, "분류가 없다"와
    # "그 페이지가 없다"를 구분하지 못한다. Kaminari 가 어차피 세는 값이라 질의도 늘지 않는다.
    #
    # post_scope 를 통과한 뒤 세므로 방문자와 관리자의 답이 다르다. 미공개 글만 있는
    # 카테고리는 방문자에게 없는 것과 같고, 관리자에게는 보인다.
    def ensure_listing_exists!
      raise ActiveRecord::RecordNotFound if @posts.total_count.zero?
    end

    # 목록 카드가 쓰는 연관을 한 번에 로드해 N+1을 제거한다.
    # - tags:        태그 배지
    # - cover_image: 썸네일 variant URL 생성
    # 본문(rich_text_content)은 더 이상 적재하지 않는다. 카드가 본문에서 쓰던 값은
    # read_time 뿐이었는데 이제 posts.word_count 로 대체돼, 목록 한 페이지마다
    # 본문 수백 KB를 끌어오던 비용이 사라졌다.
    def listing_scope
      post_scope.includes(:tags).with_attached_cover_image
    end

    def set_no_cache_headers
      response.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, private"
      response.headers["Pragma"] = "no-cache"
      response.headers["Expires"] = "0"
    end

    # Only allow a list of trusted parameters through.
    def post_params
      permitted = params.expect(post: [ :title, :summary, :author, :tag_list, :published_at, :content, :cover_image, :slug, :category, :locale, :source_post_id ])

      # 코드 블록 내용을 Base64로 인코딩하여 ActionText sanitizer를 우회
      if permitted[:content].present?
        permitted[:content] = encode_code_blocks(permitted[:content])
      end

      permitted
    end

    # <pre><code> 블록 내용 전체를 Base64로 인코딩
    # ActionText(Nokogiri)가 HTML 엔티티를 실제 HTML로 해석하는 것을 완전 방지
    # Base64는 영숫자+/+= 만 포함하므로 sanitizer가 간섭 불가
    def encode_code_blocks(html)
      html.gsub(%r{(<pre[^>]*>\s*<code[^>]*>)([\s\S]*?)(</code>\s*</pre>)}mi) do
        open_tags = $1
        code_content = $2
        close_tags = $3

        # 코드 블록 내용을 Base64로 인코딩 (UTF-8 지원)
        encoded = Base64.strict_encode64(code_content)

        "#{open_tags}BASE64:#{encoded}#{close_tags}"
      end
    end
end
