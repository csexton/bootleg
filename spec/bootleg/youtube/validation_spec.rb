RSpec.describe Bootleg::Youtube::Validation do
  def errors(title: "Title", description: "Description")
    described_class.errors(title: title, description: description)
  end

  it "accepts a normal title and description" do
    expect(errors).to be_empty
    expect(errors(title: "x" * 100, description: "")).to be_empty
  end

  it "rejects an empty or over-long title" do
    expect(errors(title: "  ")).to eq(["Title is empty"])
    expect(errors(title: "x" * 101)).to eq(["Title is 101 characters; YouTube allows 100"])
  end

  it "rejects angle brackets and multi-line titles" do
    expect(errors(title: "A <b> title")).to eq(["Title can't contain < or >"])
    expect(errors(title: "Two\nlines")).to eq(["Title must be a single line"])
    expect(errors(description: "x > y")).to eq(["Description can't contain < or >"])
  end

  it "limits the description to 5000 bytes" do
    expect(errors(description: "é" * 2501)).to eq(["Description is 5002 bytes; YouTube allows 5000"])
  end
end
