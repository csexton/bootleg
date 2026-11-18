# Skipping posts already downloaded, and --force re-downloading over them.
RSpec.describe Bootleg::Tiktok::Processor, "with an archive" do
  let(:archive)    { Bootleg::Tiktok::Archive.new(output_dir) }
  let(:downloader) { instance_double(Bootleg::Tiktok::Downloader) }
  let(:url)        { "https://www.tiktok.com/@someuser/video/111" }
  let(:old_base)   { File.join(output_dir, "someuser-2026-11-01-old-caption") }
  let(:data)       { { video_id: "111", video_url: "https://cdn/v.mp4" } }

  before do
    File.write("#{old_base}.txt", "Title:       Old caption\nVideo ID:    111\n")
    allow(Bootleg::Tiktok::Downloader).to receive(:new).and_return(downloader)
    allow(downloader).to receive(:save_video) { |_, _, base:| base || File.join(output_dir, "new") }
    allow(Bootleg::Tiktok::HtmlExtractor).to receive(:extract).and_return(data)
  end

  def processor(force: false)
    described_class.new(config, archive: archive, force: force)
  end

  it "skips a known post without fetching anything" do
    expect(processor.process(url)).to eq(:skipped)
    expect(Bootleg::Tiktok::HtmlExtractor).not_to have_received(:extract)
    expect(captured_stdout).to include("Already downloaded: #{url} (someuser-2026-11-01-old-caption)")
  end

  it "skips a short link once its page reveals a known id" do
    expect(processor.process("https://vm.tiktok.com/ZMabc/")).to eq(:skipped)
    expect(downloader).not_to have_received(:save_video)
  end

  it "downloads a new post and remembers it for the rest of the run" do
    new_url = "https://www.tiktok.com/@someuser/video/222"
    allow(Bootleg::Tiktok::HtmlExtractor).to receive(:extract).and_return(data.merge(video_id: "222"))

    expect(processor.process(new_url)).to eq(:downloaded)
    expect(downloader).to have_received(:save_video).with(hash_including(video_id: "222"), new_url, base: nil)
    expect(processor.process(new_url)).to eq(:skipped)
    expect(archive).to include("222")
  end

  it "re-downloads with force, over the existing files" do
    expect(processor(force: true).process(url)).to eq(:downloaded)
    expect(downloader).to have_received(:save_video).with(data, url, base: old_base)
  end
end
