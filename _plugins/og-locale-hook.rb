#!/usr/bin/env ruby
#
# jekyll-seo-tag prints og:locale from `locale`, falling back to the bare `lang`
# ("de"). Open Graph expects language_TERRITORY ("de_DE"), so derive it here.
# Keep in sync with `locale_pairs` in _includes/metadata-hook.html.

OG_LOCALES = {
  'en' => 'en_US', 'vi' => 'vi_VN', 'fr' => 'fr_FR', 'it' => 'it_IT',
  'de' => 'de_DE', 'es' => 'es_ES', 'pl' => 'pl_PL', 'pt-BR' => 'pt_BR',
  'pt-PT' => 'pt_PT', 'ko' => 'ko_KR', 'ru' => 'ru_RU', 'ja' => 'ja_JP',
  'tr' => 'tr_TR', 'zh-CN' => 'zh_CN', 'zh-TW' => 'zh_TW'
}.freeze

Jekyll::Hooks.register :site, :post_read do |site|
  site.posts.docs.each do |post|
    locale = OG_LOCALES[post.data['lang']]
    post.data['locale'] ||= locale if locale
  end
end
