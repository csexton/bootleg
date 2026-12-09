RSpec.describe Bootleg::Sync::Planner do
  let(:downloads) { File.join(output_dir, "downloads").tap { |d| FileUtils.mkdir_p(d) } }
  let(:batches)   { File.join(output_dir, "batches") }
  let(:today)     { Date.new(2026, 12, 4) }

  def download(name, caption, date:, video: true, audio: nil)
    base = File.join(downloads, name)
    text = "Title:       #{caption}\nDate:        #{date}\nVideo ID:    #{name.hash.abs}\n"
    text += "Audio:       #{audio}\n" if audio
    File.write("#{base}.txt", text)
    File.write("#{base}.mp4", "v") if video
    base
  end

  def batch(month, rows, uploaded: [])
    dir = File.join(batches, month)
    FileUtils.mkdir_p(dir)
    csv = "video_filename,title,publish_date,publish_time,privacy_status\n" +
          rows.map { |file, date| "#{file},T,#{date},19:00,private\n" }.join
    File.write(File.join(dir, "schedule.csv"), csv)
    state = uploaded.to_h { |f| [f, { "video_id" => "id-#{f}" }] }
    File.write(File.join(dir, "uploads.json"), JSON.generate(state)) if uploaded.any?
    dir
  end

  def plan(**options)
    described_class.new(archive: Bootleg::Tiktok::Archive.new(downloads), batches_dir: batches,
                        today: today, **options).plan
  end

  it "finds posts no batch has, from the newest scheduled post on, oldest first" do
    download("u-2026-11-01-old-unscheduled", "Old", date: "2026-11-01")
    download("u-2026-11-29-pt-8", "Dovetailed Stool pt. 8 Cleaning up", date: "2026-11-29")
    download("u-2026-11-30-vocab", "Woodworking Vocab: Chatoyancy Figure is", date: "2026-11-30")
    download("u-2026-11-30-same-day", "Same day post", date: "2026-11-30", audio: "original sound - Pal")
    download("u-2026-12-02-new", "Brand new. More text", date: "2026-12-02")
    batch("2026-12", [["12-pt-8.mp4", "2026-12-12"], ["13-vocab.mp4", "2026-12-13"]],
          uploaded: %w[12-pt-8.mp4 13-vocab.mp4])

    result = plan
    expect(result.items.map(&:title)).to eq(["Same day post", "Brand new"])
    expect(result.items.first.description).to eq("Same day post\n\nOriginal sound by Pal (TikTok)")
    expect(result.start).to eq(Date.new(2026, 12, 14))
    expect(result.pending).to be_empty
  end

  it "starts tomorrow when the schedule has run out" do
    download("u-2026-11-01-a", "A", date: "2026-11-01")
    download("u-2026-12-03-b", "B", date: "2026-12-03")
    batch("2026-11", [["01-a.mp4", "2026-11-20"]], uploaded: %w[01-a.mp4])

    expect(plan.start).to eq(Date.new(2026, 12, 5))
  end

  it "skips photo posts, which have no video" do
    download("u-2026-11-01-a", "A", date: "2026-11-01")
    download("u-2026-11-02-photos", "Photos", date: "2026-11-02", video: false)
    batch("2026-11", [["01-a.mp4", "2026-11-20"]], uploaded: %w[01-a.mp4])

    expect(plan.items).to be_empty
  end

  it "lists rows not uploaded yet" do
    download("u-2026-11-01-a", "A", date: "2026-11-01")
    dir = batch("2026-12", [["01-a.mp4", "2026-12-20"]])

    pending = plan.pending
    expect(pending.map { |p| [p.batch_dir, p.entry.video_filename] }).to eq([[dir, "01-a.mp4"]])
  end

  it "needs --since when nothing is scheduled yet" do
    download("u-2026-11-01-a", "A", date: "2026-11-01")
    download("u-2026-11-05-b", "B", date: "2026-11-05")

    expect { plan }.to raise_error(Bootleg::Error, /--since DATE/)
    expect(plan(since: "2026-11-02").items.map(&:title)).to eq(["B"])
    expect(plan(since: "2026-11-02").start).to eq(Date.new(2026, 12, 5))
  end

  it "puts each date in a monthly batch" do
    planner = described_class.new(archive: nil, batches_dir: batches)
    expect(planner.batch_dir_for(Date.new(2027, 1, 1))).to eq(File.join(batches, "2027-01"))
  end
end
