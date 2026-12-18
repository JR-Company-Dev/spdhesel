require_relative 'import'
require 'tmpdir'
class Sample < Import
  def fetch(url, hops = 0)
    case URI(url).path
    when '/'
      ['<html lang="de"><head><base href="/"><link href="/css/site.css" rel="stylesheet"></head><body class="start"><a href="/news/#teil">Übersicht</a><img src="/foto.jpg" srcset="/foto.jpg 1x, /mehr.jpg 2x"><a href="https://example.org/">Extern</a></body></html>'.b,'text/html',url]
    when '/news/'
      ['<h1 id="teil">Test</h1><a href="/">Start</a>'.b,'text/html',url]
    when '/css/site.css'
      ['@font-face{src:url("../text.woff2")}'.b,'text/css',url]
    when '/text.woff2','/foto.jpg','/mehr.jpg'
      ['test'.b,'application/octet-stream',url]
    else
      raise url
    end
  end
end
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    Sample.new.run
    page = JSON.parse(File.read('content/start.json'))
    report = JSON.parse(File.read('content/report.json'))
    raise report.inspect unless report['errors'].empty? && report['assets'].size == 4
    raise unless JSON.parse(File.read('content/routes.json')).size == 2
    raise unless page['html']['lang']=='de' && page['attributes']['class']=='start'
    raise unless page['body'].include?('/news/#teil') && page['body'].include?('Übersicht') && page['body'].include?('https://example.org/')
    raise unless page['body'].scan('/original/').size==3 && page['head'].include?('/original/')
    raise unless File.read(Dir['public/original/*.css'].first).include?('/original/')
  end
end
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    Dir.mkdir('export')
    File.write('export/index.html','<a href="/kontakt">Kontakt</a>')
    File.write('export/kontakt.html','<p>Test</p>')
    ENV['EXPORT']='export'
    Import.new.run
    raise unless JSON.parse(File.read('content/routes.json')).size == 2
  end
end
