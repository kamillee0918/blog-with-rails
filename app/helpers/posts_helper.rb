module PostsHelper
  POST_LOCALE_LABELS = { "ko" => "한국어", "ja" => "日本語" }.freeze

  def post_locale_options
    Post::LOCALES.map { |locale| [ POST_LOCALE_LABELS.fetch(locale, locale), locale ] }
  end

  # 번역글이 가리킬 수 있는 원문 후보. 원문↔번역은 한 단계뿐이라 번역글은 후보가 아니고,
  # 자기 자신도 뺀다. 언어로는 거르지 않는다 — 폼에서 언어를 바꿀 수 있으므로, 원문과
  # 언어가 같은지는 저장할 때 모델 검증이 본다.
  def source_post_options(post)
    Post.where(source_post_id: nil)
        .where.not(id: post.id)
        .order(published_at: :desc)
        .pluck(:title, :id, :locale)
        .map { |title, id, locale| [ "[#{locale}] #{title}", id ] }
  end
end
