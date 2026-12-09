// Backend sederhana untuk share kode VexCam
// npm install express multer && node server.js
const express = require('express');
const multer = require('multer');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const app = express();
const DIR = path.join(__dirname, 'uploads');
fs.mkdirSync(DIR, { recursive: true });

const upload = multer({ dest: DIR, limits: { fileSize: 15 * 1024 * 1024 } });

// Upload foto -> balikan kode
app.post('/api/upload', upload.single('photo'), (req, res) => {
  if (!req.file) return res.status(400).json({ error: 'no file' });
  const code = crypto.randomBytes(4).toString('hex');
  fs.renameSync(req.file.path, path.join(DIR, code + '.jpg'));
  res.json({ code });
});

// Ambil foto berdasarkan kode
app.get('/s/:code', (req, res) => {
  const safe = req.params.code.replace(/[^a-f0-9]/g, '');
  const file = path.join(DIR, safe + '.jpg');
  if (!fs.existsSync(file)) return res.status(404).send('Not found');
  res.type('jpeg').sendFile(file);
});

app.listen(process.env.PORT || 3000, () => console.log('VexCam server jalan'));
