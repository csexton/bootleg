RSpec.describe Bootleg::Sync::Reviewer do
  # Stands in for $EDITOR: each call returns the next saved text, built
  # from the draft it was given.
  class FakeEditor
    attr_reader :drafts

    def initialize(*edits)
      @edits  = edits
      @drafts = []
    end

    def edit(text)
      @drafts << text
      edit = @edits.shift or raise "FakeEditor: unexpected edit"
      edit.respond_to?(:call) ? edit.call(text) : edit
    end
  end

  let(:sidecar) do
    instance_double(Bootleg::Tiktok::Sidecar, title: "Dovetailed stool pt. 7 The glue-up. #woodworking",
                                              audio_label: "original sound - Clayton", base: "/d/u-2026-11-28-pt-7")
  end
  let(:item) do
    Bootleg::Sync::Planner::Item.new(sidecar: sidecar, title: "Dovetailed Stool Pt. 7",
                                     description: "Dovetailed stool pt. 7 The glue-up. #woodworking",
                                     date: Date.new(2026, 12, 11))
  end
  let(:out) { StringIO.new }

  def review(answers, editor: FakeEditor.new)
    reviewer = described_class.new(publish_time: "19:00", timezone: "America/New_York",
                                   input: StringIO.new(answers.map { |a| "#{a}\n" }.join), out: out, editor: editor)
    reviewer.review(item, 1, 3)
  end

  it "shows the original, the YouTube version and the date, and accepts" do
    expect(review(%w[a])).to eq(:accept)
    expect(out.string).to include("1 of 3", "Fri Dec 11, 2026 at 19:00 America/New_York",
                                  "Original", "Sound: original sound - Clayton",
                                  "Title:       Dovetailed Stool Pt. 7", "(22/100)")
    expect(item.title).to eq("Dovetailed Stool Pt. 7")
  end

  it "skips and quits" do
    expect(review(%w[s])).to eq(:skip)
    expect(review(%w[q])).to eq(:quit)
    expect(review([])).to eq(:quit) # end of input
  end

  it "re-prompts on an unknown answer" do
    expect(review(%w[x a])).to eq(:accept)
  end

  it "edits in the editor, confirms, and accepts" do
    editor = FakeEditor.new("Glue-Up Day\n\nNew description\n\nwith two paragraphs\n# ---- >8 ----\n# notes\n")
    expect(review(%w[e a], editor: editor)).to eq(:accept)

    expect(editor.drafts.first).to start_with("Dovetailed Stool Pt. 7\n\nDovetailed stool pt. 7 The glue-up.")
    expect(editor.drafts.first).to include("# Publishes: Fri Dec 11, 2026", "# Original TikTok caption:")
    expect(item.title).to eq("Glue-Up Day")
    expect(item.description).to eq("New description\n\nwith two paragraphs")
    expect(out.string).to include("Confirm your changes", "edited")
  end

  it "keeps the editor's notes out of the result" do
    reviewer = described_class.new(publish_time: "19:00", timezone: "UTC")
    text = reviewer.draft(item, "T", "#hashtag first line\nmore")
    expect(reviewer.parse(text)).to eq(["T", "#hashtag first line\nmore"])
  end

  it "lists problems after an invalid edit and lets it be edited again" do
    editor = FakeEditor.new("x" * 101 + "\n\nDesc", "Fixed\n\nDesc")
    expect(review(%w[e e a], editor: editor)).to eq(:accept)

    expect(out.string).to include("Title is 101 characters; YouTube allows 100")
    expect(editor.drafts[1]).to start_with("x" * 101) # the second round starts from the bad edit
    expect(item.title).to eq("Fixed")
  end

  it "discards an invalid edit" do
    editor = FakeEditor.new("<b>\n\nDesc")
    expect(review(%w[e d a], editor: editor)).to eq(:accept)
    expect(item.title).to eq("Dovetailed Stool Pt. 7")
  end

  it "goes back to editing from the confirmation" do
    editor = FakeEditor.new("First try\n\nD", ->(draft) { draft.sub("First try", "Second try") })
    expect(review(%w[e e a], editor: editor)).to eq(:accept)
    expect(editor.drafts[1]).to start_with("First try\n\nD")
    expect(item.title).to eq("Second try")
  end

  it "discards a valid edit from the confirmation, back to the suggestion" do
    editor = FakeEditor.new("Thrown away\n\nD")
    expect(review(%w[e d a], editor: editor)).to eq(:accept)
    expect(item.title).to eq("Dovetailed Stool Pt. 7")
    expect(item.description).to eq("Dovetailed stool pt. 7 The glue-up. #woodworking")
  end

  it "won't accept a suggestion YouTube would reject" do
    item.title = ""
    expect(review(%w[a s])).to eq(:skip)
    expect(out.string).to include("Title is empty")
  end

  it "reports an editor failure and returns to the prompt" do
    editor = FakeEditor.new(->(_) { raise Bootleg::Error, "The editor (vi) exited with an error" })
    expect(review(%w[e a], editor: editor)).to eq(:accept)
    expect(out.string).to include("exited with an error")
  end
end

RSpec.describe Bootleg::Sync::CLI do
  it "won't combine --review, --plan and --apply" do
    expect(described_class.new.start(%w[--review --plan p.yml])).to eq(1)
    expect(captured_stderr).to include("--review with --plan")
  end
end
