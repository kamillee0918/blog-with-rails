# frozen_string_literal: true

# 언어 전환 링크와 hreflang. 언어는 URL 로만 정한다 — 한국어는 접두사 없이(/posts/x),
# 일본어는 /ja 아래(/ja/posts/x). ApplicationController#switch_locale 참고.
module LocaleHelper
  # 지금 페이지의 언어가 아닌 쪽(ko ↔ ja).
  def other_locale
    (I18n.available_locales - [ I18n.locale ]).first
  end

  # URL 의 :locale 값. 기본 언어(한국어)는 접두사가 없으므로 nil 이다(Post#url_locale 과 같은 규칙).
  def url_locale_for(locale)
    locale.to_sym == I18n.default_locale ? nil : locale.to_s
  end

  # 언어 전환 링크가 가는 곳. 글 화면에서 공개된 상대 언어판(@counterpart, PostsController#show)이
  # 있으면 그 글로, 없으면 상대 언어의 홈으로 간다.
  def language_switch_path
    if @counterpart
      post_path(@counterpart, locale: @counterpart.url_locale)
    else
      root_path(locale: url_locale_for(other_locale))
    end
  end

  # 라벨은 가는 곳의 언어로 쓰고(한국어 페이지에서 日本語), hreflang·lang 으로 그 언어를 밝힌다.
  # turbo: false 인 이유: 언어가 바뀌면 <html lang> 과 <head> 가 통째로 달라지는데, Turbo Drive 는
  # body 만 갈아 끼운다.
  def language_switch_link
    link_to t("language_switch.label"), language_switch_path,
            hreflang: other_locale, lang: other_locale, data: { turbo: false }
  end

  # 같은 글의 언어판을 검색엔진에 알린다. 각 언어판과 x-default(기본 언어판) 한 줄씩,
  # 절대 URL 로 쓴다(canonical_url). 언어 순서는 available_locales 를 따른다.
  def post_hreflang_links(post, counterpart)
    paths = [ post, counterpart ].sort_by { |p| I18n.available_locales.index(p.locale.to_sym) }
                                 .to_h { |p| [ p.locale, post_path(p, locale: p.url_locale) ] }
    hreflang_links(paths)
  end

  # 홈(/ 와 /ja)은 서로의 언어판이다.
  def home_hreflang_links
    hreflang_links(I18n.available_locales.to_h { |l| [ l.to_s, root_path(locale: url_locale_for(l)) ] })
  end

  private

  def hreflang_links(paths_by_locale)
    default_path = paths_by_locale.fetch(I18n.default_locale.to_s) { paths_by_locale.values.first }

    tags = paths_by_locale.map { |locale, path| tag.link(rel: "alternate", hreflang: locale, href: canonical_url(path)) }
    tags << tag.link(rel: "alternate", hreflang: "x-default", href: canonical_url(default_path))
    safe_join(tags, "\n")
  end
end
