RSpec.describe Bootleg::Sync::Runner do
  let(:downloads) { File.join(output_dir, "downloads").tap { |d| FileUtils.mkdir_p(d) } }
  let(:batches)   { File.join(output_dir, "batches") }
  let(:sync)      { Bootleg::Sync::Config.new(profile: "@me", batches_dir: batches) }
  let(:youtube)   do
    Bootleg::Youtube::Config.new(timezone: "America/New_York", publish_time: "19:00", category_id: "26",
                                 default_tags: [], delay: 0)
  end
  let(:tiktok)    { config(output_dir: downloads) }
  let(:auth)      { instance_double(Bootleg::Youtube::Auth, load_token: { "refresh_token" => "r" }, refresh!: {}) }
  let(:client)    { instance_double(Bootleg::Youtube::Client) }
  let(:out)       { StringIO.new }
  let(:uploaded)  { [] }

  def download(name, caption, date:)
    base = File.join(downloads, name)
    File.write("#{base}.txt", "Title:       #{caption}\nDate:        #{date}\nVideo ID:    #{name.hash.abs}\n")
    File.write("#{base}.mp4", "v")
    base
  end

  def runner(answers = [], **options)
    input = StringIO.new(answers.map { |a| "#{a}\n" }.join)
    described_class.new(sync_config: sync, youtube_config: youtube, tiktok_config: tiktok,
                        options: { download: false, allow_non_tty: true }.merge(options),
                        input: input, out: out, auth: auth, client: client,
                        today: Date.new(2026, 12, 4), sleeper: ->(_) {})
  end

  def schedule(month)
    Bootleg::Youtube::Schedule.load(File.join(batches, month)).entries
  end

  before do
    # Already scheduled and uploaded through Dec 30.
    download("u-2026-11-30-vocab", "Woodworking Vocab: Chatoyancy Figure is", date: "2026-11-30")
    dir = File.join(batches, "2026-12")
    FileUtils.mkdir_p(File.join(dir, "videos"))
    File.write(File.join(dir, "schedule.csv"),
               "video_filename,title,publish_date,publish_time,privacy_status\n" \
               "13-vocab.mp4,Woodworking Vocab: Chatoyancy,2026-12-30,19:00,private\n")
    File.write(File.join(dir, "uploads.json"), JSON.generate("13-vocab.mp4" => { "video_id" => "old" }))

    allow(client).to receive(:insert_video) do |path, metadata|
      uploaded << [File.basename(path), metadata[:snippet][:title], metadata[:status][:publishAt]]
      { "id" => "vid#{uploaded.size}" }
    end
  end

  it "schedules new posts after the last date, across months, and uploads them" do
    download("u-2026-12-01-pt-9", "Dovetailed stool pt. 9 Finishing up", date: "2026-12-01")
    download("u-2026-12-02-chisel", "I adore a sharp chisel. Really", date: "2026-12-02")

    expect(runner(%w[y]).run).to eq(0)

    expect(schedule("2026-12").map(&:title)).to eq(["Woodworking Vocab: Chatoyancy", "Dovetailed Stool Pt. 9"])
    expect(schedule("2027-01").map { |e| [e.video_filename, e.title, e.publish_date] })
      .to eq([["01-chisel.mp4", "I adore a sharp chisel", "2027-01-01"]])
    expect(uploaded).to eq([["14-pt-9.mp4", "Dovetailed Stool Pt. 9", "2026-12-31T19:00:00-05:00"],
                            ["01-chisel.mp4", "I adore a sharp chisel", "2027-01-01T19:00:00-05:00"]])
    expect(out.string).to include("Schedule and upload 2 video(s)? [y/N]")
  end

  it "does nothing when the answer is no" do
    download("u-2026-12-01-new", "New one", date: "2026-12-01")
    expect(runner(%w[n]).run).to eq(0)
    expect(schedule("2026-12").size).to eq(1)
    expect(uploaded).to be_empty
  end

  it "reports when there's nothing to do" do
    expect(runner.run).to eq(0)
    expect(out.string).to include("Nothing new to schedule")
  end

  it "changes nothing in a dry run, and doesn't log in" do
    download("u-2026-12-01-new", "New one", date: "2026-12-01")
    allow(auth).to receive(:refresh!).and_raise(Bootleg::Error, "YouTube login expired or was revoked")
    expect(auth).not_to receive(:login)

    expect(runner(dry_run: true).run).to eq(0)
    expect(out.string).to include("login expired", "Thu 2026-12-31  New one", "Dry run")
    expect(schedule("2026-12").size).to eq(1)
  end

  it "logs in again up front when the login has expired" do
    download("u-2026-12-01-new", "New one", date: "2026-12-01")
    allow(auth).to receive(:refresh!).and_raise(Bootleg::Error, "YouTube login expired or was revoked")
    expect(auth).to receive(:login).with(open_browser: false).ordered
    expect(client).to receive(:insert_video).ordered.and_return("id" => "v")

    expect(runner(yes: true, browser: false).run).to eq(0)
  end

  it "applies the review's edits and closes up dates over skipped videos" do
    download("u-2026-12-01-a", "Skip me", date: "2026-12-01")
    download("u-2026-12-02-b", "Keep me", date: "2026-12-02")
    editor = Object.new
    def editor.edit(_text) = "Kept and renamed\n\nNew description #edited"

    expect(runner(%w[s e a], review: true).tap { |r| r.instance_variable_set(:@editor, editor) }.run).to eq(0)

    entry = schedule("2026-12").last
    expect(entry.to_h).to include(title: "Kept and renamed", description: "New description #edited",
                                  tags: "edited,shorts", publish_date: "2026-12-31")
    expect(out.string).to include("2 of 2 ── Thu Dec 31, 2026")
  end

  it "schedules nothing when the review is quit" do
    download("u-2026-12-01-a", "A", date: "2026-12-01")
    expect(runner(%w[q], review: true).run).to eq(0)
    expect(schedule("2026-12").size).to eq(1)
    expect(out.string).to include("nothing was scheduled")
  end

  it "refuses titles YouTube would reject without --review" do
    download("u-2026-12-01-a", "A title with <angle> brackets", date: "2026-12-01")
    expect { runner(yes: true).run }.to raise_error(Bootleg::Error, /--review/)
    expect(schedule("2026-12").size).to eq(1)
  end

  it "uploads rows left over from an earlier run" do
    download("u-2026-12-01-left", "Left over", date: "2026-12-01")
    File.write(File.join(batches, "2026-12", "videos", "14-left.mp4"), "v")
    File.open(File.join(batches, "2026-12", "schedule.csv"), "a") { |f| f.puts "14-left.mp4,Left over,2026-12-31,19:00,private" }

    expect(runner.run).to eq(0)
    expect(out.string).to include("1 video(s) already in a batch but not uploaded yet")
    expect(uploaded.map(&:first)).to eq(["14-left.mp4"])
  end

  it "downloads the profile's new posts first" do
    allow(Bootleg::Tiktok::ProfileExtractor).to receive(:extract)
      .with("https://www.tiktok.com/@me", pages: 1).and_return(%w[u1 u2])
    processor = instance_double(Bootleg::Tiktok::Processor)
    allow(Bootleg::Tiktok::Processor).to receive(:new).and_return(processor)
    allow(processor).to receive(:process).with("u1") do
      download("u-2026-12-01-fresh", "Fresh", date: "2026-12-01")
      :downloaded
    end
    allow(processor).to receive(:process).with("u2").and_return(:skipped)

    expect(runner(yes: true, download: true).run).to eq(0)
    expect(out.string).to include("1 new, 1 already downloaded")
    expect(uploaded.map { |u| u[1] }).to eq(["Fresh"])
  end
end

RSpec.describe Bootleg::Sync::Runner, "--plan and --apply" do
  let(:downloads) { File.join(output_dir, "downloads").tap { |d| FileUtils.mkdir_p(d) } }
  let(:batches)   { File.join(output_dir, "batches") }
  let(:plan_path) { File.join(output_dir, "plan.yml") }
  let(:sync)      { Bootleg::Sync::Config.new(profile: "@me", batches_dir: batches) }
  let(:youtube)   do
    Bootleg::Youtube::Config.new(timezone: "America/New_York", publish_time: "19:00", category_id: "26",
                                 default_tags: [], delay: 0)
  end
  let(:auth)      { instance_double(Bootleg::Youtube::Auth, load_token: { "refresh_token" => "r" }, refresh!: {}) }
  let(:client)    { instance_double(Bootleg::Youtube::Client) }
  let(:out)       { StringIO.new }
  let(:uploaded)  { [] }

  def download(name, caption, date:, audio: nil)
    base = File.join(downloads, name)
    text = "Title:       #{caption}\nDate:        #{date}\nVideo ID:    #{name.hash.abs}\n"
    text += "Audio:       #{audio}\n" if audio
    File.write("#{base}.txt", text)
    File.write("#{base}.mp4", "v")
    base
  end

  def runner(**options)
    described_class.new(sync_config: sync, youtube_config: youtube, tiktok_config: config(output_dir: downloads),
                        options: { download: false }.merge(options), input: StringIO.new, out: out,
                        auth: auth, client: client, today: Date.new(2026, 12, 9), sleeper: ->(_) {})
  end

  def schedule
    Bootleg::Youtube::Schedule.load(File.join(batches, "2026-12")).entries
  end

  def edit_plan
    data = YAML.safe_load_file(plan_path)
    yield data
    File.write(plan_path, YAML.dump(data))
  end

  let!(:first)  { download("u-2026-12-01-stool", "Making a Dovetailed Step Stool Four pieces", date: "2026-12-01") }
  let!(:second) { download("u-2026-12-02-joinary", "The joinary was fun. More", date: "2026-12-02", audio: "original sound - DJ") }

  before do
    download("u-2026-11-30-vocab", "Woodworking Vocab: Chatoyancy Figure is", date: "2026-11-30")
    FileUtils.mkdir_p(File.join(batches, "2026-12"))
    File.write(File.join(batches, "2026-12", "schedule.csv"),
               "video_filename,title,publish_date,publish_time,privacy_status\n" \
               "13-vocab.mp4,Woodworking Vocab: Chatoyancy,2026-12-13,19:00,private\n")
    File.write(File.join(batches, "2026-12", "uploads.json"), JSON.generate("13-vocab.mp4" => { "video_id" => "old" }))
    allow(client).to receive(:insert_video) do |path, metadata|
      uploaded << [File.basename(path), metadata[:snippet][:title], metadata[:status][:publishAt]]
      { "id" => "vid#{uploaded.size}" }
    end
  end

  it "writes a plan with dates, originals and suggestions, and schedules nothing" do
    expect(runner(plan: plan_path).run).to eq(0)

    text = File.read(plan_path)
    expect(text).to start_with("# bootleg sync plan.")
    expect(text).to include("bootleg sync --apply #{plan_path}")
    data = YAML.safe_load(text)
    expect(data).to include("version" => 1, "start" => "2026-12-14", "publish_time" => "19:00",
                            "timezone" => "America/New_York")
    expect(data["videos"].map { |v| v.values_at("post", "publishes", "title", "skip") }).to eq(
      [[first, "2026-12-14", "Making a Dovetailed Step Stool Four pieces", false],
       [second, "2026-12-15", "The joinary was fun", false]]
    )
    expect(data["videos"][1]).to include("original" => "The joinary was fun. More", "sound" => "original sound - DJ",
                                         "description" => "The joinary was fun. More\n\nOriginal sound by DJ (TikTok)")
    expect(schedule.size).to eq(1)
    expect(uploaded).to be_empty
  end

  it "doesn't open a login while planning" do
    allow(auth).to receive(:refresh!).and_raise(Bootleg::Error, "YouTube login expired or was revoked")
    expect(auth).not_to receive(:login)
    expect(runner(plan: plan_path).run).to eq(0)
  end

  it "applies the edited plan: titles, descriptions, skips and order" do
    runner(plan: plan_path).run
    edit_plan do |data|
      data["videos"][0]["title"] = "Making a Dovetailed Step Stool"
      data["videos"][1]["title"] = "The joinery was fun"
      data["videos"][1]["description"] = "Fixed typo #joinery"
      data["videos"].reverse!
    end

    expect(runner(apply: plan_path).run).to eq(0)
    expect(schedule.drop(1).map { |e| e.to_h.values_at(:title, :description, :tags, :publish_date) }).to eq(
      [["The joinery was fun", "Fixed typo #joinery", "joinery,shorts", "2026-12-14"],
       ["Making a Dovetailed Step Stool", "Making a Dovetailed Step Stool Four pieces", "shorts", "2026-12-15"]]
    )
    expect(uploaded.map { |u| u[1] }).to eq(["The joinery was fun", "Making a Dovetailed Step Stool"])
  end

  it "closes up dates over skipped videos" do
    runner(plan: plan_path).run
    edit_plan { |data| data["videos"][0]["skip"] = true }

    expect(runner(apply: plan_path).run).to eq(0)
    expect(schedule.last.to_h.values_at(:title, :publish_date)).to eq(["The joinary was fun", "2026-12-14"])
  end

  it "refuses titles YouTube would reject" do
    runner(plan: plan_path).run
    edit_plan { |data| data["videos"][0]["title"] = "x" * 101 }

    expect { runner(apply: plan_path).run }.to raise_error(Bootleg::Error, /fix them in/)
    expect(out.string).to include("Title is 101 characters")
    expect(schedule.size).to eq(1)
  end

  it "refuses a plan the batches have moved on from" do
    runner(plan: plan_path).run
    File.open(File.join(batches, "2026-12", "schedule.csv"), "a") { |f| f.puts "14-other.mp4,Other,2026-12-14,19:00,private" }

    expect { runner(apply: plan_path).run }.to raise_error(Bootleg::Error, /next open date is now 2026-12-15/)
  end

  it "refuses a post that's been scheduled since" do
    runner(plan: plan_path).run
    File.open(File.join(batches, "2026-12", "schedule.csv"), "a") { |f| f.puts "14-stool.mp4,Stool,2026-12-14,19:00,private" }

    expect { runner(apply: plan_path).run }.to raise_error(Bootleg::Error, /Already scheduled.*u-2026-12-01-stool/)
  end

  it "dry-runs an apply" do
    runner(plan: plan_path).run
    expect(runner(apply: plan_path, dry_run: true).run).to eq(0)
    expect(out.string).to include("Dry run")
    expect(schedule.size).to eq(1)
  end

  it "rejects files that aren't plans" do
    File.write(plan_path, "just: text\n")
    expect { runner(apply: plan_path).run }.to raise_error(Bootleg::Error, /isn't a sync plan/)
    expect { runner(apply: File.join(output_dir, "nope.yml")).run }.to raise_error(Bootleg::Error, /not found/)
  end
end
