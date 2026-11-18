RSpec.describe Bootleg::Tiktok::Archive do
  subject(:archive) { described_class.new(output_dir) }

  def sidecar(name, body)
    File.write(File.join(output_dir, name), body)
  end

  before do
    sidecar("a.txt", "Title:       A\nVideo ID:    111\n")
    sidecar("b.json", '{"title":"B","video_id":"222"}')
    sidecar("a.json", '{"title":"A again","video_id":"111"}')   # the .txt wins
    sidecar("notes.txt", "just some notes\n")                     # no id, ignored
    sidecar("broken.json", "{nope")                               # unreadable, ignored
  end

  it "indexes posts by id from their sidecars" do
    expect(archive.sidecars.map(&:video_id)).to contain_exactly("111", "222")
    expect(archive.base_for("111")).to eq(File.join(output_dir, "a"))
    expect(archive).to include(222)
    expect(archive).not_to include("333")
  end

  it "learns about posts downloaded during the run" do
    archive.add("333", "/x/c")
    expect(archive.base_for("333")).to eq("/x/c")
  end

  it "is empty for a directory that doesn't exist yet" do
    expect(described_class.new(File.join(output_dir, "nope")).sidecars).to be_empty
  end
end
