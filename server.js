const http = require('http');
const fs = require('fs');
const path = require('path');

const port = process.env.PORT ? parseInt(process.env.PORT, 10) : 5173;
const root = process.cwd();

const mime = {
	'.html': 'text/html; charset=utf-8',
	'.js': 'application/javascript; charset=utf-8',
	'.css': 'text/css; charset=utf-8',
	'.json': 'application/json; charset=utf-8',
	'.svg': 'image/svg+xml',
	'.png': 'image/png',
	'.jpg': 'image/jpeg',
	'.jpeg': 'image/jpeg',
	'.gif': 'image/gif',
	'.ico': 'image/x-icon',
};

function send(res, status, content, type) {
	res.writeHead(status, { 'Content-Type': type || 'text/plain; charset=utf-8' });
	res.end(content);
}

function safeJoin(base, target) {
	const targetPath = path.posix.normalize('/' + target.replace(/\\/g, '/'));
	return path.join(base, targetPath);
}

const server = http.createServer((req, res) => {
	const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
	let filePath = safeJoin(root, urlPath);

	fs.stat(filePath, (err, stats) => {
		if (!err && stats.isDirectory()) {
			filePath = path.join(filePath, 'index.html');
		}

		fs.readFile(filePath, (err2, data) => {
			if (err2) {
				// Fallback to index.html for root-only paths
				if (urlPath === '/' || urlPath === '') {
					const indexPath = path.join(root, 'index.html');
					return fs.readFile(indexPath, (e3, indexData) => {
						if (e3) return send(res, 404, 'Not Found');
						send(res, 200, indexData, 'text/html; charset=utf-8');
					});
				}
				return send(res, 404, 'Not Found');
			}
			const ext = path.extname(filePath).toLowerCase();
			send(res, 200, data, mime[ext] || 'application/octet-stream');
		});
	});
});

server.listen(port, () => {
	console.log(`Static server running at http://localhost:${port}`);
});
