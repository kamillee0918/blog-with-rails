class Post < ApplicationRecord
  has_and_belongs_to_many :tags
  has_rich_text :content

  # === 언어 ===
  #
  # 언어별 글은 별도 행이다. 번역글은 source_post 로 원문을 가리키고, 일본어로만
  # 쓴 글은 source_post 가 비어 있다. 원문↔번역은 한 단계만 둔다(번역의 번역 금지).
  #
  # touch: 번역글이 생기거나 바뀌면 원문 페이지의 언어 전환 링크도 바뀌어야 하는데,
  # 원문 레코드는 그대로라 ETag(stale?(@post))가 움직이지 않는다. tag_list= 가
  # 스스로를 touch 하는 것과 같은 이유다.
  LOCALES = %w[ko ja].freeze

  belongs_to :source_post, class_name: "Post", optional: true, touch: true, inverse_of: :translations
  has_many :translations, class_name: "Post", foreign_key: :source_post_id, inverse_of: :source_post,
                          dependent: :nullify

  # 한국어는 공백으로 나눈 단어 수(word_count)를 분당 180 단어로, 띄어쓰기가 거의
  # 없는 일본어는 공백을 뺀 글자 수를 분당 500 자로 나눈다. 일본어 값은 실제 글을
  # 보고 조정할 출발점이다.
  WORDS_PER_MINUTE = 180
  JA_CHARS_PER_MINUTE = 500

  # === 표지 variant ===
  #
  # 뷰가 실제로 요청하는 변환에만 이름을 붙인다. ImageHelper 는 인라인 해시 대신
  # 이 이름들을 참조하므로, 여기 없는 조합은 애초에 만들어지지 않는다. 예전에는
  # 헬퍼가 해시를 직접 넘겼고 여기 이름들은 아무도 부르지 않는 죽은 정의였다.
  #
  # 폭·포맷·품질은 variant 키의 재료다(ActiveStorage::Variation#key). 하나라도
  # 바꾸면 볼륨에 이미 구워 둔 WebP 가 통째로 무효화되어 방문자 요청 안에서
  # 전부 다시 만들어지므로, 값을 옮길 때는 그 비용을 감수한다는 뜻인지 확인할 것.
  # 키가 그대로임은 test/models/cover_variants_test.rb 가 못 박아 둔다.
  COVER_QUALITY = 80

  # responsive_image_tag 의 srcset. 폭만 제한하고 높이는 원본 비율을 따른다.
  COVER_SRCSET_VARIANTS = [ 380, 640, 800, 1024, 1280, 1920 ]
    .index_with { |width| :"srcset_#{width}" }.freeze

  # srcset 의 기본 이미지(=img src)로 쓰는 폭. sizes 속성의 기준과 같다.
  COVER_DEFAULT_WIDTH = 1024

  # optimized_image_tag 의 프리셋. 폭과 높이를 모두 제한한다.
  COVER_SIZES = {
    thumbnail: [ 160, 160 ],
    small: [ 380, 250 ],
    medium: [ 640, 430 ],
    large: [ 1024, 688 ],
    hero: [ 1920, 1080 ]
  }.freeze

  # 첨부 직후 ActiveStorage::TransformJob 이 미리 구워 두는 것들.
  #
  # 이것이 없으면 방문자의 첫 요청 안에서 libvips 가 돌고, 그 메모리 피크가
  # 2026-08-09 의 503 을 만들었다(fly.toml 의 WEB_CONCURRENCY 주석 참고).
  #
  # 지금 뷰가 그리는 것은 srcset 전부와 :small 뿐이라 그 둘만 굽는다. 나머지
  # 프리셋은 정의만 두고 굽지 않는다 — 아무도 요청하지 않는 variant 를 굽는 것은
  # 볼륨과 CPU 만 쓴다. 뷰에서 새 프리셋을 쓰기 시작하면 여기에 더할 것.
  PREPROCESSED_COVER_VARIANTS = (COVER_SRCSET_VARIANTS.values + [ :small ]).freeze

  has_one_attached :cover_image do |attachable|
    COVER_SRCSET_VARIANTS.each do |width, name|
      attachable.variant name, resize_to_limit: [ width, nil ], format: :webp,
                               saver: { quality: COVER_QUALITY },
                               preprocessed: PREPROCESSED_COVER_VARIANTS.include?(name)
    end

    COVER_SIZES.each do |name, (width, height)|
      attachable.variant name, resize_to_limit: [ width, height ], format: :webp,
                               saver: { quality: COVER_QUALITY },
                               preprocessed: PREPROCESSED_COVER_VARIANTS.include?(name)
    end
  end

  # === Validations ===
  validates :title, presence: true
  validates :published_at, presence: true
  validates :category, presence: true
  validates :locale, inclusion: { in: LOCALES }
  # slug는 선택사항 (한국어 제목 대응). 번역글이 원문과 같은 slug 를 쓰므로 언어 안에서만 유일하다.
  validates :slug, uniqueness: { scope: :locale }, allow_blank: true
  validates :locale, uniqueness: { scope: :source_post_id, message: "번역이 이미 있습니다" }, if: :source_post_id?
  validate :source_post_must_be_an_original_in_another_locale

  # === Callbacks ===
  before_validation :generate_slug
  before_save :sync_word_count

  # === Scopes ===
  scope :published, -> { where("published_at <= ?", Time.current) }
  scope :by_category, ->(category) { where(category: category) }
  scope :recent, -> { order(published_at: :desc) }
  scope :by_year, ->(year) {
    start_date = Date.new(year.to_i, 1, 1).beginning_of_day
    end_date = Date.new(year.to_i, 12, 31).end_of_day
    where(published_at: start_date..end_date)
  }
  scope :search, ->(query) {
    return none if query.blank?
    sanitized = "%#{sanitize_sql_like(query)}%"
    left_joins(:tags)
      .where("LOWER(posts.title) LIKE LOWER(:q) OR LOWER(posts.summary) LIKE LOWER(:q) OR LOWER(tags.name) LIKE LOWER(:q)", q: sanitized)
      .distinct
  }
  scope :by_tag, ->(tag) {
    return none if tag.blank?
    joins(:tags).where("LOWER(tags.name) = LOWER(?)", tag.strip).distinct
  }

  # === URL에 사용할 파라미터 ===
  # slug가 있으면 slug, 없으면 id 사용
  def to_param
    slug.presence || id.to_s
  end

  # === ID 또는 slug로 레코드 찾기 ===
  # `all`을 경유하므로 Post.published.find_by_slug_or_id!(...) 처럼
  # 현재 스코프를 유지한 채 호출할 수 있다 (미공개 글 노출 방지).
  def self.find_by_slug_or_id(param)
    # 숫자로만 구성되면 id로 찾기, 아니면 slug로 찾기
    if param.to_s.match?(/\A\d+\z/)
      all.find_by(id: param) || find_by_slug_preferring_default_locale(param)
    else
      find_by_slug_preferring_default_locale(param) || all.find_by(id: param)
    end
  end

  # 번역글은 원문과 slug 를 공유하므로, 언어를 거르지 않은 스코프에서는 같은 slug 가
  # 둘 걸린다. 그대로 find_by 하면 어느 쪽이 나올지 DB 마음이라, LOCALES 순서대로
  # 기본 언어(한국어) 글을 고른다 — 언어 접두사 없는 /posts/:slug 가 가리키는 글이다.
  def self.find_by_slug_preferring_default_locale(param)
    all.in_order_of(:locale, LOCALES).find_by(slug: param)
  end
  private_class_method :find_by_slug_preferring_default_locale

  def self.find_by_slug_or_id!(param)
    find_by_slug_or_id(param) || raise(ActiveRecord::RecordNotFound, "Couldn't find Post")
  end

  # 연도별 게시글 수 (archive 사이드바용)
  def self.yearly_archive_counts
    pluck(:published_at).compact.group_by { |date| date.year.to_s }.transform_values(&:count)
  end

  # === Instance Methods ===

  # URL 의 언어 접두사. 기본 언어(한국어)는 접두사가 없다(/posts/x), 일본어는 /ja/posts/x.
  # 다른 언어의 글로 가는 링크·리다이렉트에서 post_path(post, locale: post.url_locale) 로 쓴다.
  # 같은 언어 안의 링크는 라우트가 현재 요청의 locale 을 이어 받으므로 넘기지 않아도 된다.
  def url_locale
    locale == I18n.default_locale.to_s ? nil : locale
  end

  # 같은 글의 다른 언어판. 원문이면 그 언어의 번역을, 번역이면 원문(또는 원문의 다른 언어
  # 번역)을 돌려준다. 공개 여부는 보지 않으므로 호출하는 쪽이 방문자에게 보이는 범위를
  # scope 로 넘긴다 — 예약 공개된 번역을 미리 가리키지 않게.
  def counterpart(target_locale, scope: Post.all)
    target_locale = target_locale.to_s
    return nil if target_locale == locale

    original = source_post || self
    candidates = scope.where(locale: target_locale)

    if original.locale == target_locale
      candidates.find_by(id: original.id)
    else
      candidates.find_by(source_post_id: original.id)
    end
  end

  # 이전/다음/추천 글은 같은 언어 안에서만 고른다. 한국어 글 아래에 일본어 글이 걸리면
  # 링크가 언어를 넘나들고, 글 하나를 번역하면 원문과 번역이 서로의 이웃이 된다.

  # 이전 게시글 (published_at 기준)
  # 카드가 커버 이미지를 그리므로 첨부를 함께 적재한다. 빠뜨리면 카드 한 장당
  # attachment/blob 조회가 두 번씩 더 붙는다.
  def previous_post
    Post.published.where(locale: locale).with_attached_cover_image.where("published_at < ?", published_at).recent.first
  end

  # 다음 게시글 (published_at 기준)
  def next_post
    Post.published.where(locale: locale).with_attached_cover_image.where("published_at > ?", published_at).order(published_at: :asc).first
  end

  # 추천 게시글: 같은 태그를 가진 게시글 (공개된 글만 노출)
  def recommended_posts(limit: 3)
    my_tag_ids = tags.pluck(:id)
    return [] if my_tag_ids.empty?

    Post.published
        .where(locale: locale)
        .with_attached_cover_image
        .joins("INNER JOIN posts_tags ON posts_tags.post_id = posts.id")
        .where("posts_tags.tag_id IN (?)", my_tag_ids)
        .where.not(id: id)
        .distinct
        .limit(limit)
  end

  # 폼 호환용: 쉼표 구분 문자열 ↔ Tag associations
  def tag_list
    tags.pluck(:name).join(", ")
  end

  def tag_list=(names)
    assigned = names.to_s.split(",").map(&:strip).reject(&:blank?).uniq.map do |name|
      Tag.find_or_create_by_name(name)
    end
    return if assigned.map(&:id).sort == tags.map(&:id).sort

    self.tags = assigned

    # HABTM 할당은 posts_tags 만 바꾸고 posts.updated_at 은 건드리지 않는다.
    # 태그만 수정하면 update 가 dirty 속성을 못 찾아 UPDATE 자체를 건너뛰므로,
    # ETag 와 cache_version 이 그대로라 독자에게 옛 태그가 계속 보인다.
    touch if persisted?
  end

  # 저장 시점에 세어 둔 word_count 를 쓴다. 목록 카드마다 본문을 파싱하던 것을
  # 없애기 위한 것이므로, 여기서 content 를 건드리면 의미가 사라진다.
  def read_time
    per_minute = locale == "ja" ? JA_CHARS_PER_MINUTE : WORDS_PER_MINUTE
    minutes = [ 1, (word_count.to_i / per_minute.to_f).ceil ].max
    "#{minutes} min read"
  end

  # 코드 블록 내용을 복원하여 표시용 콘텐츠 반환
  # Base64 인코딩된 코드 블록 → 원래 HTML 엔티티로 디코딩
  # 기존 ⟦ERB_*⟧ placeholder 게시글도 폴백으로 지원 (하위 호환)
  def rendered_content
    return content if content.body.blank?

    html = content.body.to_s

    # Base64 인코딩된 코드 블록 디코딩
    #
    # 디코딩 정규식이 인코딩 쪽(PostsController#encode_code_blocks)보다 넓게 잡힌다.
    # 인코딩은 <pre> 바로 뒤에 <code> 가 와야 하지만, 그 사이에 다른 태그가 있으면
    # 인코딩을 건너뛴 채 저장되고 Action Text sanitizer 가 렌더 시점에 그 태그를
    # 제거해 여기서는 매칭된다. 그러면 BASE64: 뒤가 유효한 Base64 가 아니라
    # strict_decode64 가 ArgumentError 를 던지고, 해당 게시글은 글을 다시 저장할
    # 때까지 모든 방문자에게 500 이 된다. \w 가 _ 를 포함하는 것도 같은 경로다.
    # 디코딩에 실패하면 원문을 그대로 두는 편이 페이지를 못 여는 것보다 낫다.
    html = html.gsub(%r{(<pre[^>]*>\s*<code[^>]*>)\s*BASE64:([\w+/=]+)\s*(</code>\s*</pre>)}mi) do
      open_tags = $1
      encoded = $2
      close_tags = $3
      original = Regexp.last_match(0)
      begin
        decoded = Base64.strict_decode64(encoded).force_encoding("UTF-8")
        "#{open_tags}#{decoded}#{close_tags}"
      rescue ArgumentError
        Rails.logger.warn("Post##{id}: 코드 블록 Base64 디코딩 실패, 원문을 그대로 표시한다")
        original
      end
    end

    # 기존 ⟦ERB_*⟧ placeholder 폴백 (하위 호환)
    html = html.gsub("⟦ERB_EQ⟧", "&lt;%=")
    html = html.gsub("⟦ERB_HASH⟧", "&lt;%#")
    html = html.gsub("⟦ERB_OPEN⟧", "&lt;%")
    html = html.gsub("⟦ERB_CLOSE⟧", "%&gt;")

    html.html_safe
  end

  # 커버 이미지 캡션 반환
  def cover_image_caption
    return nil unless cover_image.attached?

    cover_image.blob.metadata["caption"]
  end

  private

  # 원문↔번역을 한 단계로 묶어 두는 규칙. 원문이 번역글이거나, 번역글이 딸린 글이
  # 다시 번역글이 되면 "이 글의 일본어판"을 한 번에 찾을 수 없게 된다.
  def source_post_must_be_an_original_in_another_locale
    return if source_post.nil?

    if source_post == self
      errors.add(:source_post, "자기 자신을 원문으로 지정할 수 없습니다")
    elsif source_post.source_post_id.present?
      errors.add(:source_post, "번역글은 원문이 될 수 없습니다")
    elsif source_post.locale == locale
      errors.add(:source_post, "원문과 언어가 같습니다")
    elsif persisted? && translations.exists?
      errors.add(:source_post, "번역글이 딸린 글은 다른 글의 번역글이 될 수 없습니다")
    end
  end

  # read_time 이 쓸 단어 수를 저장 시점에 한 번만 센다.
  # Action Text 본문은 posts 컬럼이 아니라서 게시글 자체는 dirty 로 표시되지 않지만,
  # before_save 는 변경이 없어도 실행되므로 여기서 다시 세어 두면 항상 최신이다.
  #
  # 일본어는 단어 대신 글자를 센다(공백 제외). 저장된 본문의 코드 블록은 BASE64: 로
  # 인코딩되어 있어서, 공백으로 나누는 한국어에서는 블록 하나가 1 단어지만 글자로
  # 세면 인코딩 길이만큼 부풀어 읽기 시간이 수 분씩 늘어난다. 그래서 먼저 걷어 낸다.
  def sync_word_count
    text = content.to_plain_text.to_s

    self.word_count =
      if locale == "ja"
        text.gsub(%r{BASE64:[A-Za-z0-9+/=]+}, "").gsub(/\s+/, "").length
      else
        text.split.size
      end
  end

  # 영어 제목은 자동 slug 생성, 한국어 제목은 slug 비워둠 (ID로 접근)
  # 번역글은 원문의 slug 를 그대로 받는다 — 일본어 제목은 parameterize 하면 비어 버리고,
  # /posts/x 와 /ja/posts/x 가 짝을 이루는 편이 주소만 보고도 원문을 알 수 있다.
  def generate_slug
    return if slug.present?  # 이미 slug가 있으면 유지

    if source_post&.slug.present?
      self.slug = source_post.slug
      return
    end

    return unless title.present?

    generated = title.parameterize
    # parameterize 결과가 있을 때만 slug 설정 (영어 제목)
    # 한국어 제목은 빈 문자열이 되므로 slug를 nil로 유지
    self.slug = generated.presence
  end
end
