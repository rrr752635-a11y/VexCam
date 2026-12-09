class AppConfig {
  // Teks watermark di pojok foto
  static const String watermarkText = 'VexOnTop';

  // Ganti dengan URL backend kamu (lihat README & folder server/)
  static const String uploadUrl = 'https://your-server.com/api/upload';
  // Harus diakhiri '/s/'  -> link lengkap: downloadBase + kode
  static const String downloadBase = 'https://your-server.com/s/';
}
