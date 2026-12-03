# frozen_string_literal: true

namespace :cover do
  # 번역글은 원문과 slug 를 공유하므로 slug 로는 원문(한국어 글)이 잡힌다.
  # 원문 표지를 번역글에 붙일 때는 DST 에 번역글의 id 를 준다.
  desc "다른 글의 표지를 그대로 재사용한다 (SRC=슬러그|id DST=슬러그|id, FORCE=1 이면 기존 표지 교체, 번역글은 id 로 지정)"
  task reuse: :environment do
    src = ENV["SRC"].to_s.strip
    dst = ENV["DST"].to_s.strip

    if src.empty? || dst.empty?
      abort("SRC 와 DST 가 필요합니다 — 예: bin/rails cover:reuse SRC=past-part-2 DST=past-part-2-problem-1-walkthrough")
    end

    result = CoverBlobs.reuse(source: src, target: dst, force: ENV["FORCE"].present?)
    blob = result.blob

    case result.status
    when :attached
      puts "붙였습니다 — #{result.target.title}"
    when :unchanged
      puts "이미 같은 표지를 쓰고 있습니다 — #{result.target.title}"
    when :blocked
      abort("이미 다른 표지가 있습니다 (#{result.target.cover_image.blob.filename}). " \
            "바꾸려면 FORCE=1 을 붙이세요 — #{result.target.title}")
    end

    size = ActiveSupport::NumberHelper.number_to_human_size(blob.byte_size)
    puts "  blob ##{blob.id} #{blob.filename} (#{size}) / 분석됨: #{blob.analyzed? ? "예" : "아니오"}"
    puts "  이 blob 을 쓰는 곳: #{ActiveStorage::Attachment.where(blob_id: blob.id).count}건 — 파일은 늘지 않았습니다"
  rescue CoverBlobs::Error, ActiveRecord::RecordNotFound => e
    abort(e.message)
  end

  desc "표지 variant 를 미리 굽는다 (방문자 요청 안에서 libvips 가 도는 것을 막는다)"
  task warm: :environment do
    result = CoverBlobs.warm

    puts "표지 #{result.covers}건 / variant #{result.requested}개 확인"
    puts "  새로 만든 것: #{result.built}개"

    result.errors.each { |message| warn "  실패 — #{message}" }
    abort("일부 variant 를 만들지 못했습니다. 머신 메모리를 줄이기 전에 해결하세요.") if result.errors.any?
  end
end
