import http.server, urllib.parse, sys
PAGE = '''<html><body><form name="login_form" method="post"><input type="text" name="user"><input type="password" name="passwd"></form>
<script> var username = ""; var errMsg = ""; var respStatus = "%s"; var respMsg = "%s";</script></body></html>'''
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self,*a): pass
    def send(self, code, body, headers={}):
        self.send_response(code)
        for k,v in headers.items(): self.send_header(k,v)
        self.send_header('Content-Length', str(len(body.encode()))); self.end_headers(); self.wfile.write(body.encode())
    def do_GET(self):
        if self.path.startswith('/portal-redirect'): return self.send(302, '', {'Location': 'http://127.0.0.1:%d/login' % PORT})
        if self.path.startswith('/open'): return self.send(200, 'intranet page')
        self.send(200, PAGE % ('', ''))
    def do_POST(self):
        n = int(self.headers.get('Content-Length', 0)); f = urllib.parse.parse_qs(self.rfile.read(n).decode(), keep_blank_values=True)
        g = lambda k: f.get(k, [''])[0]
        if self.path.startswith('/challenge'): return self.send(200, PAGE % ('Challenge', 'Enter your token'))
        if self.path.startswith('/500'): return self.send(500, 'boom')
        ok = g('user') == 'DOM\\alex' and g('escapeUser') == 'DOM\\\\alex' and g('passwd') == 'p&ss+w=rd %x' and g('ok') == 'Login'
        if ok: return self.send(200, '<html><head><title>Authentication Portal</title></head><body><h1>User Authenticated</h1><p>You have been successfully authenticated.</p></body></html>')
        self.send(200, PAGE % ('Error', 'Authentication failed: <b>Invalid username or password</b>'))
PORT = int(sys.argv[1])
http.server.HTTPServer(('127.0.0.1', PORT), H).serve_forever()
