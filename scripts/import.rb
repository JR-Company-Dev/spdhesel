require 'nokogiri'
require 'json'
require 'uri'
require 'digest'
require 'fileutils'
require 'open3'
require 'set'

class Import
  HOME = 'https://www.spd-hesel.de/'
  HOSTS = %w[www.spd-hesel.de spd-hesel.de]
  def initialize
    @todo = Set.new([HOME])
    @seen = Set.new
    @assets = {}
    @errors = {}
    @routes = {}
    @external = Set.new
  end

  def resolve(base, ref)
    return if !ref || ref.strip.empty? || ref.start_with?('#')
    u = URI.join(base, ref.strip.gsub(/[^\x21-\x7e]/) { |s| URI::DEFAULT_PARSER.escape(s) })
    return unless u.is_a?(URI::HTTP) && HOSTS.include?(u.host) && !u.userinfo && [80,443].include?(u.port)
    u.fragment = nil
    u.to_s
  rescue URI::Error
    nil
  end

  def fetch(url, hops = 0)
    raise 'Zu viele Weiterleitungen' if hops > 6
    if ENV['EXPORT']
      root = File.realpath(ENV.fetch('EXPORT'))
      path = URI::DEFAULT_PARSER.unescape(URI(url).path)
      file = File.expand_path('.'+path, root)
      file = File.join(file,'index.html') if File.directory?(file)
      file += '.html' if !File.exist?(file) && File.exist?(file+'.html')
      file = File.realpath(file)
      raise 'Pfad außerhalb des Exports' unless file.start_with?(root+'/')
      type = {'.html'=>'text/html','.htm'=>'text/html','.css'=>'text/css','.js'=>'text/javascript'}
      return [File.binread(file),type.fetch(File.extname(file),'application/octet-stream'),url]
    end
    sleep 0.25
    puts url
    data, err, status = Open3.capture3('curl','-fsS','--max-time','35','--max-filesize','52428800','--compressed','-w',"\n%{content_type}\n%{redirect_url}",url, binmode:true)
    raise err unless status.success?
    data, _, redirect = data.rpartition("\n")
    data, _, type = data.rpartition("\n")
    return [data,type,url] if redirect.empty?
    target = resolve(url,redirect)
    raise 'Externe Weiterleitung' unless target
    fetch(target,hops+1)
  end

  def css(text, base)
    text.gsub(/url\(\s*(['"]?)([^'")]+)\1\s*\)|@import\s+['"]([^'"]+)['"]/i) do
      raw, ref, imp = $&, $2, $3
      raw.sub(imp || ref) { asset(base,imp || ref) }
    end
  end

  def asset(base, ref)
    url = resolve(base,ref)
    unless url
      @external << ref if ref =~ %r{^(https?:)?//}
      return ref
    end
    hash = ref[/#.*$/].to_s
    return @assets[url]+hash if @assets.key?(url)
    data,type,final = fetch(url)
    raise 'HTML statt Datei' if type.include?('text/html')
    ext = URI(final).path[/\.[a-zA-Z0-9]{1,8}$/].to_s
    ext = '.css' if type.include?('text/css')
    ext = '.js' if type.include?('javascript')
    path = '/original/'+Digest::SHA256.hexdigest(url)[0,24]+ext
    @assets[url] = path
    data = css(data.force_encoding('UTF-8').scrub,final) if ext == '.css'
    File.binwrite('public'+path,data)
    path+hash
  rescue StandardError => e
    @errors[url] = e.message
    @assets[url] = url
    url+hash
  end

  def route(url)
    u = URI(url)
    path = u.path.sub(%r{^/},'').sub(%r{/$},'')
    return 'seiten/'+Digest::SHA256.hexdigest(url)[0,20] if u.query || path =~ /[^a-zA-Z0-9_.\/-]/ || path.split('/').any? { |s| s.empty? || s.start_with?('.') }
    path
  end

  def page(url)
    raw,type,base = fetch(url)
    raise 'Keine HTML-Seite' unless type.include?('html')
    doc = Nokogiri::HTML5(raw,base,'UTF-8')
    base = resolve(base,doc.at_css('base')&.[]('href')) || base
    doc.css('base[href]').remove
    doc.css('a[href],area[href]').each do |a|
      ref = a['href']
      dest = resolve(base,ref)
      next unless dest
      if URI(dest).path =~ /\.(pdf|jpg|jpeg|png|svg|zip|webp|docx?|ics|mp4)$/i
        a['href'] = asset(base,ref)
      elsif URI(dest).path =~ %r{^/(typo3/|login|logout|admin/)}i || dest =~ /[?&](logout|action=delete|preview=)/i
        a['href'] = dest
      else
        @todo << dest unless @seen.include?(dest)
        slug = route(dest)
        a['href'] = (slug.empty? ? '/' : '/'+slug+'/')+ref[/#.*$/].to_s
      end
    end
    doc.css('form').each { |n| n['action'] = resolve(base,n['action']) || n['action'] || url }
    doc.css('img,script,source,video,audio,track,input,link,use').each do |n|
      next if n.name == 'link' && n['rel'].to_s !~ /stylesheet|icon|preload/i
      %w[src data-src data-lazy-src poster href xlink:href].each { |k| n[k] = asset(base,n[k]) if n[k] }
      %w[srcset data-srcset].each do |k|
        next unless n[k] && !n[k].include?('data:')
        n[k] = n[k].split(',').map { |s| s.strip.sub(/^\S+/) { |ref| asset(base,ref) } }.join(', ')
      end
    end
    doc.css('[style]').each { |n| n['style'] = css(n['style'],base) }
    doc.css('style').each { |n| n.content = css(n.content,base) }
    attrs = lambda { |node| node.attribute_nodes.map { |a| [a.name,a.value] }.to_h }
    path = route(url)
    file = path.empty? ? 'start.json' : Digest::SHA256.hexdigest(path)[0,20]+'.json'
    body = doc.at_css('body')
    File.write('content/'+file,JSON.pretty_generate(html:attrs.call(doc.at_css('html')),head:doc.at_css('head').inner_html,attributes:attrs.call(body),body:body.inner_html))
    @routes[path] = {path:path,file:file,url:url}
  end

  def run
    FileUtils.mkdir_p(['content','public/original'])
    until @todo.empty? || @seen.size >= 600
      url = @todo.first
      @todo.delete(url)
      @seen << url
      next if @routes.key?(route(url))
      begin
        page(url)
      rescue StandardError => e
        raise if url == HOME
        @errors[url] = e.message
      end
    end
    File.write('content/report.json',JSON.pretty_generate(errors:@errors,pending:@todo.to_a,external:@external.to_a,assets:@assets))
    File.write('content/routes.json',JSON.pretty_generate(@routes.values))
    puts "#{@routes.size} Seiten, #{@assets.size} Dateiverweise, #{@errors.size} Fehler, #{@todo.size} offen. Siehe content/report.json."
  end
end
Import.new.run if $PROGRAM_NAME == __FILE__
