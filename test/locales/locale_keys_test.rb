require "test_helper"

# 운영은 i18n.fallbacks 라서 ja.yml 에 키가 빠지면 오류 없이 한국어 문구가 나간다.
# 화면만 보고는 놓치기 쉬우므로 두 파일의 키 집합이 같은지 여기서 확인한다.
class LocaleKeysTest < ActiveSupport::TestCase
  def keys_of(locale)
    flatten(YAML.load_file(Rails.root.join("config/locales/#{locale}.yml")).fetch(locale.to_s)).sort
  end

  def flatten(hash, prefix = nil)
    hash.flat_map do |key, value|
      path = [ prefix, key ].compact.join(".")
      value.is_a?(Hash) ? flatten(value, path) : [ path ]
    end
  end

  test "ko.yml 과 ja.yml 의 키가 같다" do
    assert_equal keys_of(:ko), keys_of(:ja)
  end

  test "ja 의 문구는 한국어로 대체되지 않고 ja.yml 에서 온다" do
    keys_of(:ja).each do |key|
      assert I18n.exists?(key, :ja, fallback: false), "ja.#{key} 가 로드되지 않았다"
    end
  end
end
