require "rails_helper"

# Guards the latency-class queue routing (scalability skill): realtime work must
# never share a queue with image variants or mail. Asserts declarations only —
# no Sidekiq/Redis needed, runs on the :test adapter.
RSpec.describe "Job queue assignment", type: :job do
  it "routes message broadcasts to the realtime queue" do
    expect(BroadcastRoomMessageJob.new.queue_name).to eq("realtime")
  end

  it "routes image variant processing to the default queue" do
    expect(ProcessMessageImagesJob.new.queue_name).to eq("default")
  end

  it "routes voice-note transcoding to the default queue (heavy work, not realtime)" do
    expect(TranscodeVoiceNoteJob.new.queue_name).to eq("default")
  end

  it "routes realtime eviction (connection drop) to the realtime queue" do
    expect(DisconnectAccountConnectionsJob.new.queue_name).to eq("realtime")
  end
end
