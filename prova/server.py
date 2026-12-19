import http.server,os,sys,urllib.parse
D=os.path.dirname(os.path.abspath(__file__))
class H(http.server.SimpleHTTPRequestHandler):
  def __init__(s,*a,**k):super().__init__(*a,directory=D,**k)
  def do_POST(s):
    q=dict(urllib.parse.parse_qsl(urllib.parse.urlparse(s.path).query));b=s.rfile.read(int(s.headers['Content-Length']));n=os.path.basename(q['n'])
    if q.get('log'):print('LOG',n,b.decode()[:1500],flush=True)
    else:open(os.path.join(D,'out_'+n),'wb').write(b);print('FILE',n,len(b),flush=True)
    s.send_response(200);s.end_headers();s.wfile.write(b'ok')
  def log_message(s,*a):pass
http.server.ThreadingHTTPServer(('127.0.0.1',8123),H).serve_forever()
