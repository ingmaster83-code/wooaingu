# frozen_string_literal: true
# 시군구·시·시도별 1인 가구, 인구 추이, 연령대(시도), 시군구 안 동네 순위 페이지
require 'json'
require_relative 'ingu_generator'

module Jekyll
  class InguExtraPage < PageWithoutAFile
    def initialize(site, dir, title, desc, body, faq)
      super(site, site.source, dir, 'index.html')
      self.content = body
      self.data = { 'layout' => 'extra', 'title' => title, 'description' => desc[0, 155], 'faq' => faq.map { |q, a| { 'q' => q, 'a' => a } } }
    end
  end

  class InguExtraGenerator < Generator
    safe true
    priority :low

    TOP = {
      'pop' => { name: '인구 많은 동네', col: '인구', val: ->(r) { r['tot'] }, fmt: ->(v) { "#{IText.fmt(v)}명" }, asc: false, min: ->(_) { true } },
      'single' => { name: '1인 가구 비율 높은 동네', col: '1인 가구 비율', val: ->(r) { r['r1'] }, fmt: ->(v) { IText.pct(v) }, asc: false, min: ->(r) { r['hh'].to_i >= 500 } },
      'old' => { name: '65세 이상 비율 높은 동네', col: '65세 이상 비율', val: ->(r) { r['r65'] }, fmt: ->(v) { IText.pct(v) }, asc: false, min: ->(r) { r['tot'] >= 500 } },
      'young' => { name: '20·30대 비율 높은 동네', col: '20·30대 비율', val: ->(r) { r['r2039'] }, fmt: ->(v) { IText.pct(v) }, asc: false, min: ->(r) { r['tot'] >= 500 } },
      'kids' => { name: '14세 이하 아이 비율 높은 동네', col: '14세 이하 비율', val: ->(r) { r['r014'] }, fmt: ->(v) { IText.pct(v) }, asc: false, min: ->(r) { r['tot'] >= 500 } },
      'grow' => { name: '1년 인구 증감 순위', col: '1년 증감률', val: ->(r) { r['g12'] }, fmt: ->(v) { IText.spct(v) }, asc: false, min: ->(r) { r['tot'] >= 500 } }
    }.freeze

    def generate(site)
      dir = File.join(site.source, '_rawdata')
      meta = JSON.parse(File.read(File.join(dir, 'ingu_meta.json'), encoding: 'utf-8'))
      dongs = JSON.parse(File.read(File.join(dir, 'ingu_dong.json'), encoding: 'utf-8'))
      ym = meta['ym']
      args = [-1, -3, -12, -36].map { |n| IText.month_add(ym, n) }
      dongs.each { |r| InguGenerator.derive(r, *args) }
      @site = site
      @ym = ym
      @yl = IText.ymlabel(ym)
      @count = 0
      @links = Hash.new { |h, k| h[k] = [] }

      areas = []
      dongs.group_by { |r| [r['do'], r['sg']] }.each { |(d, s), l| areas << [d, s, l, :sg] }
      dongs.select { |r| IText.city_of(r['sg']) }.group_by { |r| [r['do'], IText.city_of(r['sg'])] }.each { |(d, c), l| areas << [d, c, l, :city] }
      dos = dongs.group_by { |r| r['do'] }
      dos.each { |d, l| areas << [d, nil, l, :do] }

      nat = InguGenerator.agg('전국', dongs)
      @nat = nat
      @has = { 'house' => {}, 'trend' => {} }
      areas.each do |d, s, l, _|
        @has['house'][[d, s]] = l.any? { |r| r['hh'].to_i.positive? && r['o8'] && r['o8'].sum.positive? }
        @has['trend'][[d, s]] = series(l, 'tr').size >= 6
      end
      areas.each do |d, s, l, kind|
        st = InguGenerator.agg(s || d, l)
        house_page(d, s, l, st, areas, kind)
        trend_page(d, s, l, st, areas, kind)
        top_pages(d, s, l, st) if kind != :do && l.size >= 5
      end
      dos.each { |d, l| age_pages(d, l, InguGenerator.agg(d, l)) }

      site.pages.each do |p|
        d = p.data['doShort']
        next unless d

        key = case p.data['layout']
              when 'sigungu' then [d, p.data['sigungu']]
              when 'city' then [d, p.data['city'] || p.data['sigungu']]
              when 'do' then [d, nil]
              end
        p.data['extraLinks'] = @links[key].map { |u, t| { 'url' => u, 'label' => t } } if key && @links.key?(key)
      end
      Jekyll.logger.info 'InguExtra:', "가구·추이·순위·시도연령 페이지 #{@count}개"
    end

    private

    def h(s)
      s.to_s.gsub('&', '&amp;').gsub('<', '&lt;').gsub('"', '&quot;')
    end

    def q(s)
      InguGenerator.q(s)
    end

    def f(n)
      IText.fmt(n)
    end

    def url(kind, d, s, tail = nil)
      "/#{kind}/#{[d, s].compact.map { |x| q(x) }.join('/')}/#{tail ? "#{tail}/" : ''}"
    end

    def region_url(d, s)
      s ? "/region/#{q(d)}/#{q(s)}/" : "/region/#{q(d)}/"
    end

    def nm(d, s)
      s ? "#{d} #{s}" : d
    end

    def crumb(d, s, last)
      out = %(<nav class="breadcrumb" aria-label="위치"><a href="/">홈</a><span>›</span><a href="#{region_url(d, nil)}">#{h(d)}</a>)
      out += %(<span>›</span><a href="#{region_url(d, s)}">#{h(s)}</a>) if s
      "#{out}<span>›</span><span>#{h(last)}</span></nav>"
    end

    def table(heads, rows)
      "<div class=\"tbl-wrap\"><table class=\"trade-tbl\"><thead><tr>#{heads.map { |x| "<th>#{h(x)}</th>" }.join}</tr></thead>" \
        "<tbody>#{rows.map { |r| "<tr>#{r.map { |c| "<td>#{c}</td>" }.join}</tr>" }.join}</tbody></table></div>"
    end

    def title2(t)
      "<h2 class=\"group-title\">#{h(t)}</h2>"
    end

    def chips(list)
      "<div class=\"chip-row\">#{list.map { |u, t| "<a class=\"chip\" href=\"#{u}\">#{h(t)}</a>" }.join}</div>"
    end

    def ad
      '<div class="ad-slot">{% include ad.html %}</div>'
    end

    def note
      '<div class="tip-box"><h2>통계 기준</h2><p>행정안전부 주민등록 인구통계(매월 말일 기준)를 행정동 단위로 합산했습니다. 주민등록 주소지 기준이라 실제 거주 인구·가구와 다를 수 있습니다.</p></div>'
    end

    def add(path, title, desc, d, s, last, head, lead, body, faq)
      html = "#{crumb(d, s, last)}<div class=\"region-page-header\"><h1>#{h(head)}</h1><p>#{@yl} 말일 기준</p></div>" \
             "<p class=\"summary-p\">#{h(lead)}</p>#{ad}#{body}{% include faq.html %}#{note}"
      @site.pages << InguExtraPage.new(@site, path, title, desc, html, faq)
      @count += 1
    end

    def dong_link(r)
      "<a href=\"#{InguGenerator.dong_url(r)}\">#{h(r['dong'])}</a>"
    end

    # 하위 단위(시도면 시군구, 그 외에는 동네)
    def children(d, l, kind)
      if kind == :do
        l.group_by { |r| r['sg'] }.map { |s, x| ["<a href=\"#{region_url(d, s)}\">#{h(s)}</a>", InguGenerator.agg(s, x)] }
      else
        l.map { |r| [dong_link(r), r] }
      end
    end

    def peers(areas, d, s, kind, base)
      list = areas.select { |dd, ss, _, k| kind == :do ? k == :do && dd != d : dd == d && ss != s && k != :do }
      list.select { |dd, ss, _, _| @has[base][[dd, ss]] }.map { |dd, ss, _, _| [url(base, dd, ss), ss || dd] }
    end

    def house_page(d, s, l, st, areas, kind)
      withh = l.select { |r| r['hh'] && r['o8'] }
      return if withh.empty? || !st['hh'].positive?

      hs = (0..4).map { |i| withh.sum { |r| r['hs'][i] } }
      o8 = (0..7).map { |i| withh.sum { |r| r['o8'][i] } }
      o8f = (0..7).map { |i| withh.sum { |r| r['o8f'][i] } }
      total = hs.sum.to_f
      one = o8.sum
      return unless total.positive? && one.positive?

      top = o8.each_with_index.max_by { |v, _| v }
      female = o8f.sum
      name = nm(d, s)
      diff = st['r1'] - @nat['r1']
      lead = "#{name}의 세대수는 #{f(st['hh'])}세대이고 이 가운데 1인 가구가 #{f(one)}세대(#{IText.pct(st['r1'])})입니다. " \
             "전국 평균 #{IText.pct(@nat['r1'])}보다 #{format('%.1f', diff.abs)}%p #{diff >= 0 ? '높습니다' : '낮습니다'}. " \
             "1인 가구는 #{IText.i_ga(InguGenerator::ONE_LABELS[top[1]])} #{f(top[0])}세대로 가장 많고, 여성 1인 가구가 #{IText.pct(female * 100.0 / one)}입니다."
      body = title2('가구원 수별 세대') + table(%w[가구원\ 수 세대 비중], ['1인', '2인', '3인', '4인', '5인 이상'].each_with_index.map { |x, i| [x, f(hs[i]), IText.pct(hs[i] / total * 100)] })
      body += title2('연령대별 1인 가구') + table(%w[연령대 1인\ 가구 남성 여성 비중], InguGenerator::ONE_LABELS.each_with_index.map { |x, i| [x, "<b>#{f(o8[i])}</b>", f(o8[i] - o8f[i]), f(o8f[i]), IText.pct(o8[i] * 100.0 / one)] })
      kids = children(d, l, kind).select { |_, x| x['r1'] }.sort_by { |_, x| -x['r1'] }
      body += ad + title2(kind == :do ? '시군구별 1인 가구' : '동네별 1인 가구')
      body += table([kind == :do ? '시군구' : '동네', '세대수', '1인 가구 비율', '세대당 인구'], kids.map { |n, x| [n, f(x['hh']), IText.pct(x['r1']), x['hhn'] ? format('%.2f', x['hhn']) : '-'] })
      pr = peers(areas, d, s, kind, 'house')
      body += title2('다른 지역 1인 가구') + chips(pr) unless pr.empty?
      add(url_dir('house', d, s), "#{name} 1인 가구 비율 #{IText.pct(st['r1'])} - 세대수·연령별 (#{IText.ymshort(@ym)})", lead, d, s, '1인 가구',
          "#{name} 1인 가구·세대 구성", lead, body,
          [["#{s || d}의 1인 가구는 몇 세대인가요?", "#{@yl} 기준 #{f(one)}세대이며 전체 #{f(st['hh'])}세대의 #{IText.pct(st['r1'])}입니다."],
           ["1인 가구가 가장 많은 연령대는?", "#{InguGenerator::ONE_LABELS[top[1]]} #{f(top[0])}세대로 1인 가구의 #{IText.pct(top[0] * 100.0 / one)}를 차지합니다."]])
      @links[[d, s]] << [url('house', d, s), '1인 가구·세대 구성']
    end

    def url_dir(kind, d, s, tail = nil)
      [kind, d, s, tail].compact.join('/')
    end

    def series(l, key)
      acc = Hash.new { |hh, k| hh[k] = [0, 0, 0, 0, 0, 0] }
      l.each do |r|
        r[key].each do |m, tot, hh, h1, old, kid|
          a = acc[m]
          [tot, hh, h1, old, kid].each_with_index { |v, i| a[i] += v.to_i }
          a[5] += 1
        end
      end
      acc.select { |_, a| a[5] == l.size }.sort.map { |m, a| [m, *a[0, 5]] }
    end

    def trend_page(d, s, l, st, areas, kind)
      tr = series(l, 'tr')
      yr = series(l, 'yr')
      return if tr.size < 6

      name = nm(d, s)
      first = tr.first
      last = tr.last
      diff = last[1] - first[1]
      lead = "#{name}의 인구는 #{IText.ymlabel(first[0])} #{f(first[1])}명에서 #{IText.ymlabel(last[0])} #{f(last[1])}명으로 #{f(diff.abs)}명 #{diff >= 0 ? '늘었습니다' : '줄었습니다'}(#{IText.spct(diff * 100.0 / first[1])}). " \
             "같은 기간 세대수는 #{f(first[2])}세대에서 #{f(last[2])}세대가 됐고, 65세 이상 비율은 #{IText.pct(first[4] * 100.0 / first[1])}에서 #{IText.pct(last[4] * 100.0 / last[1])}로 바뀌었습니다."
      body = ''
      if yr.size >= 2
        body += title2('연도별 같은 달 비교') + table(%w[기준월 인구 세대수 1인\ 가구 65세\ 이상 14세\ 이하], yr.reverse.map { |m, t, hh, h1, old, kid| [IText.ymlabel(m), "<b>#{f(t)}</b>", f(hh), f(h1), f(old), f(kid)] })
      end
      rows = tr.each_with_index.map do |(m, t, hh, _, old, _), i|
        dd = i.zero? ? '-' : IText.sdiff(t - tr[i - 1][1])
        [IText.ymlabel(m), "<b>#{f(t)}</b>", dd, f(hh), IText.pct(old * 100.0 / t)]
      end
      body += title2("월별 인구 추이 (#{tr.size}개월)") + table(%w[기준월 인구 전월\ 대비 세대수 65세\ 이상], rows.reverse)
      kids = children(d, l, kind).select { |_, x| x['g12'] }.sort_by { |_, x| -x['g12'] }
      unless kids.empty?
        body += ad + title2(kind == :do ? '시군구별 1년 증감' : '동네별 1년 증감')
        body += table([kind == :do ? '시군구' : '동네', '인구', '1년 증감', '증감률'], kids.map { |n, x| [n, f(x['tot']), x['d12'] ? IText.sdiff(x['d12']) : '-', IText.spct(x['g12'])] })
      end
      pr = peers(areas, d, s, kind, 'trend')
      body += title2('다른 지역 인구 추이') + chips(pr) unless pr.empty?
      add(url_dir('trend', d, s), "#{name} 인구 추이 - 월별·연도별 인구 변화 (#{IText.ymshort(@ym)})", lead, d, s, '인구 추이',
          "#{name} 인구 추이", lead, body,
          [["#{s || d} 인구는 늘고 있나요, 줄고 있나요?", "최근 #{tr.size}개월 동안 #{f(diff.abs)}명 #{diff >= 0 ? '늘었습니다' : '줄었습니다'}."],
           ["#{s || d}의 현재 인구는?", "#{IText.ymlabel(last[0])} 말일 기준 주민등록 인구 #{f(last[1])}명, #{f(last[2])}세대입니다."]])
      @links[[d, s]] << [url('trend', d, s), '인구 추이']
    end

    def top_pages(d, s, l, st)
      name = nm(d, s)
      made = TOP.filter_map do |k, sp|
        list = l.select { |r| sp[:min].call(r) && sp[:val].call(r) }.sort_by { |r| [-sp[:val].call(r), r['id']] }
        [k, sp, list] if list.size >= 5
      end
      made.each do |k, sp, list|
        a = list.first
        z = list.last
        lead = "#{name} #{list.size}개 동네를 #{sp[:col]} 순으로 정리했습니다. 1위는 #{a['dong']}(#{sp[:fmt].call(sp[:val].call(a))}), 2위 #{list[1]['dong']}(#{sp[:fmt].call(sp[:val].call(list[1]))}), " \
               "3위 #{list[2]['dong']}(#{sp[:fmt].call(sp[:val].call(list[2]))})이며 가장 낮은 곳은 #{z['dong']}(#{sp[:fmt].call(sp[:val].call(z))})입니다."
        rows = list.each_with_index.map { |r, i| [i + 1, dong_link(r), "<b>#{sp[:fmt].call(sp[:val].call(r))}</b>", "#{f(r['tot'])}명", r['hh'] ? f(r['hh']) : '-', "#{format('%.1f', r['avg'])}세"] }
        body = table(['순위', '동네', sp[:col], '인구', '세대수', '평균 연령'], rows)
        body += ad + title2("#{s} 다른 순위") + chips(made.reject { |kk, _, _| kk == k }.map { |kk, x, _| [url('top', d, s, kk), x[:name]] })
        add(url_dir('top', d, s, k), "#{name} #{sp[:name]} 순위 (#{IText.ymshort(@ym)})", lead, d, s, sp[:name], "#{name} #{sp[:name]}", lead, body,
            [["#{s}에서 #{sp[:col]} 1위 동네는?", "#{a['dong']}입니다. #{sp[:col]} #{sp[:fmt].call(sp[:val].call(a))}, 인구 #{f(a['tot'])}명입니다."]])
        @links[[d, s]] << [url('top', d, s, k), sp[:name]]
      end
    end

    def age_pages(d, l, st)
      by_sg = l.group_by { |r| r['sg'] }.map { |s, x| [s, InguGenerator.agg(s, x)] }
      (0..9).each do |i|
        slug = InguGenerator::AGE_SLUG[i]
        lab = InguGenerator::BUCKETS[i]
        name = InguGenerator::AGE_NAME[i]
        n, m, fm = InguGenerator.grp(st, i)
        share = n * 100.0 / st['tot']
        nat = InguGenerator.grp(@nat, i)[0] * 100.0 / @nat['tot']
        ranked = by_sg.map { |s, x| [s, InguGenerator.grp(x, i)[0], x['tot']] }
        lead = "#{d}의 #{name} 주민등록 인구는 #{f(n)}명(남자 #{f(m)}명, 여자 #{f(fm)}명)으로 전체의 #{IText.pct(share)}입니다. 전국 평균 #{IText.pct(nat)}보다 #{format('%.1f', (share - nat).abs)}%p #{share >= nat ? '높습니다' : '낮습니다'}."
        body = title2("시군구별 #{lab} 인구") + table(['시군구', "#{lab} 인구", '비율', '전체 인구'],
                                               ranked.sort_by { |_, c, _| -c }.map { |s, c, t| ["<a href=\"/age/#{q(d)}/#{q(s)}/#{slug}/\">#{h(s)}</a>", "<b>#{f(c)}</b>", IText.pct(c * 100.0 / t), f(t)] })
        body += ad + title2('다른 연령대') + chips((0..9).reject { |j| j == i }.map { |j| ["/age/#{q(d)}/#{InguGenerator::AGE_SLUG[j]}/", InguGenerator::AGE_NAME[j]] })
        top = ranked.max_by { |_, c, t| c.to_f / t }
        add("age/#{d}/#{slug}", "#{d} #{name} 인구 #{f(n)}명 - 시군구별 #{lab} 비율 (#{IText.ymshort(@ym)})", lead, d, nil, name, "#{d} #{name} 인구", lead, body,
            [["#{d}에서 #{lab} 비율이 가장 높은 시군구는?", "#{top[0]}입니다. #{lab} 비율이 #{IText.pct(top[1] * 100.0 / top[2])}입니다."]])
        @links[[d, nil]] << ["/age/#{q(d)}/#{slug}/", name]
      end
    end
  end
end
