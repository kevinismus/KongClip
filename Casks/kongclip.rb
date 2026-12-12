cask "kongclip" do
  version "1.1.0"
  sha256 "51b2103ab42d99f71177247b08c45bb2531aed49849cb32619ed4922259f97df"

  url "https://github.com/kevinismus/KongClip/releases/download/v#{version}/KongClip-#{version}-universal.dmg"
  name "KongClip"
  desc "Native macOS clipboard history manager inspired by Windows Win+V"
  homepage "https://github.com/kevinismus/KongClip"

  depends_on macos: ">= :sonoma"

  app "KongClip.app"

  zap trash: [
    "~/Library/Application Support/KongClip",
    "~/Library/Preferences/com.kevinismus.KongClip.plist",
  ]
end
