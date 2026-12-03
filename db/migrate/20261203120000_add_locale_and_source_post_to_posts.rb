class AddLocaleAndSourcePostToPosts < ActiveRecord::Migration[8.1]
  # 일본어 글을 같은 posts 테이블에 언어별 행으로 둔다. 번역글마다 본문(Action Text),
  # 표지, 태그, 공개일이 따로 필요해서, 행을 나누면 그 기능들을 그대로 쓸 수 있다.
  #
  # - locale: 기존 글은 전부 한국어이므로 기본값으로 채워진다.
  # - source_post_id: 번역글이 원문을 가리킨다. 일본어로만 쓴 글은 비워 둔다.
  #   원문을 지우면 번역글은 독립 글로 남는다(nullify).
  # - slug: 번역글이 원문과 같은 slug 를 써서 /posts/x 와 /ja/posts/x 가 짝을 이루도록
  #   유일성을 언어 단위로 좁힌다.
  # - (source_post_id, locale): 원문 하나에 같은 언어 번역은 하나뿐이다. 원문으로
  #   번역글을 찾는 조회도 이 인덱스의 앞 열로 받으므로 단독 인덱스는 두지 않는다.
  #
  # 되돌릴 때 주의: 같은 slug 의 ko/ja 글이 생긴 뒤에는 slug 단독 unique 인덱스를
  # 다시 만들 수 없어 down 이 실패한다.
  def change
    add_column :posts, :locale, :string, null: false, default: "ko"
    add_reference :posts, :source_post, index: false,
                                        foreign_key: { to_table: :posts, on_delete: :nullify }

    remove_index :posts, :slug, unique: true
    add_index :posts, [ :locale, :slug ], unique: true
    add_index :posts, [ :source_post_id, :locale ], unique: true
  end
end
