RSpec.describe Bootleg::Sync::Titler do
  def suggest(caption)
    described_class.suggest(caption)
  end

  it "title-cases a series name and its part number" do
    expect(suggest("Dovetailed stool pt. 5 Cutting the joinery in the stretcher. #woodworking"))
      .to eq("Dovetailed Stool Pt. 5")
    expect(suggest("Inlay Dovetails Pt. 1 This is the part")).to eq("Inlay Dovetails Pt. 1")
  end

  it "turns 'Pt 3 of X' into 'X Pt. 3'" do
    expect(suggest("Pt 3 of Art Deco Dovetails Is there anything more satisfying?"))
      .to eq("Art Deco Dovetails Pt. 3")
    expect(suggest("Part 4 of the Art Deco Dovetails. Chopping out the waste"))
      .to eq("Art Deco Dovetails Pt. 4")
  end

  it "keeps a label's term and drops the sentence it runs into" do
    expect(suggest("Woodworking Vocab: Witness Mark A few strategically placed pencil marks"))
      .to eq("Woodworking Vocab: Witness Mark")
    expect(suggest("Woodworking Vocab: Arris Not all woodworking jargon is unnecessary."))
      .to eq("Woodworking Vocab: Arris")
    expect(suggest("Woodworking Vocab: Truth Okay, we absolutely do say \"straight.\""))
      .to eq("Woodworking Vocab: Truth")
    expect(suggest("Woodworking Vocab: ✨Chatoyancy✨ Figure is often associated with grain"))
      .to eq("Woodworking Vocab: Chatoyancy")
    expect(suggest("Woodworking Vocab: “Offer” Or \"offer up\" In traditional woodworking"))
      .to eq("Woodworking Vocab: Offer")
  end

  it "treats a label followed by an ordinary sentence as a sentence" do
    expect(suggest("Shooting Plane Tip: Use feeler gauges under one side."))
      .to eq("Shooting Plane Tip: Use feeler gauges under one side")
  end

  it "uses the first sentence, cut where the caption's title runs into its body" do
    expect(suggest("I adore a sharp chisel.  Although I'd normally do this with a plane"))
      .to eq("I adore a sharp chisel")
    expect(suggest("Showing off my elasto-brass mallet My friend Kevin from @PersonMakeObject"))
      .to eq("Showing off my elasto-brass mallet")
    expect(suggest("The sound of flat: thunk.  Very satisfying")).to eq("The sound of flat: thunk")
  end

  it "doesn't cut at a name after a connecting word" do
    expect(suggest("Morning coffee with Filbert")).to eq("Morning coffee with Filbert")
    expect(suggest("Banff, Jasper, and Yoho were everything we hoped. More later"))
      .to eq("Banff, Jasper, and Yoho were everything we hoped")
  end

  it "keeps questions and drops hashtags" do
    expect(suggest("So you wanna make art? #woodworking #art")).to eq("So you wanna make art?")
  end

  it "shortens to YouTube's 100 characters at a word boundary" do
    caption = "What’s more satisfying: getting the fit just right, or being the first to comment about " \
              "wood movement? #woodworking"
    title = suggest(caption)
    expect(title.length).to be <= 100
    expect(title).to eq("What’s more satisfying: getting the fit just right, or being the first to comment about wood…")
  end

  it "returns an empty title for an empty caption" do
    expect(suggest("  #woodworking ")).to eq("")
  end
end
