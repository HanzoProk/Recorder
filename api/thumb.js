export default async function handler(req, res) {
  const { placeId } = req.query;
  if (!placeId) {
    return res.status(400).json({ error: "placeId wajib diisi" });
  }

  try {
    // 1. Ubah PlaceId menjadi UniverseId
    const uniRes = await fetch(`https://apis.roblox.com/universes/v1/places/${placeId}/universe`);
    const uniData = await uniRes.json();
    const universeId = uniData.universeId;

    if (!universeId) {
      return res.status(404).json({ error: "UniverseId tidak ditemukan" });
    }

    // 2. Ambil gambar thumbnail/icon resmi dari Roblox
    const imgRes = await fetch(
      `https://thumbnails.roblox.com/v1/games/icons?universeIds=${universeId}&size=512x512&format=Png&isCircular=false`
    );
    const imgData = await imgRes.json();
    const imageUrl = imgData.data?.[0]?.imageUrl;

    if (!imageUrl) {
      return res.status(404).json({ error: "Gambar tidak ditemukan" });
    }

    // Cache selama 24 jam agar loading super cepat
    res.setHeader("Cache-Control", "s-maxage=86400, stale-while-revalidate");
    return res.redirect(302, imageUrl);
  } catch (err) {
    return res.status(500).json({ error: "Gagal mengambil thumbnail Roblox" });
  }
}
