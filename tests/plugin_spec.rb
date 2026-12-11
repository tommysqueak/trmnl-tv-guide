# frozen_string_literal: true

# This plugin's tests, run with `trmnlp test` (add `--report report` for a page of every screen it drew).
# Docs: https://github.com/usetrmnl/trmnlp#testing-plugins
RSpec.describe 'UK TV Guide' do
  # Canned answers for the requests the plugin makes, its polling urls and its transform's own, e.g.
  #   { 'https://api.example.com/*' => { json: { temperature: 21 } } }
  let(:mocks) do
    { 'https://raw.githubusercontent.com/dp247/Freeview-EPG/*' =>
      { body: File.read(File.join(__dir__, 'fixtures', 'epg.xml')) } }
  end

  # The values of the custom fields in src/settings.yml to test with.
  let(:custom_fields) { {} }

  # Every view on TRMNL's devices, a failing API and every select option, checked for page errors and leaked values.
  it_behaves_like 'a publishable recipe'

  # A picture of the full view, compared pixel for pixel on every run. Record it once with
  # `trmnlp test --update` (or the workflow's update_snapshots run) and commit tests/snapshots.
  #
  # it 'looks as it did' do
  #   expect(trmnl.render(mocks:, custom_fields:)).to match_snapshot
  # end

  describe 'transform' do
    it 'fetches the EPG and lists the four hardcoded channels' do
      run = trmnl.transform(mocks:)

      expect(run.error).to be_nil
      expect(run.requests.map { it[:url] }).to include(a_string_including('dp247/Freeview-EPG'))
      expect(run.data.fetch('channels').map { it.fetch('name') }).to eq(
        ['BBC One London HD', 'ITV1 HD', 'Channel 4 London HD', '5 HD']
      )
    end

    it 'picks Now and the next two programmes per channel' do
      run = trmnl.transform(now: '2030-01-02T20:30:00Z', mocks:)
      channels = run.data.fetch('channels').to_h { [it.fetch('name'), it] }

      bbc = channels.fetch('BBC One London HD')
      expect(bbc.dig('now', 'title')).to eq('Evening News')
      expect(bbc.fetch('next').map { it.fetch('title') }).to eq(['Drama Hour', 'Late Film'])

      itv = channels.fetch('ITV1 HD')
      expect(itv.fetch('now')).to be_nil
      expect(itv.fetch('next').map { it.fetch('title') }).to eq(['Midweek Quiz', 'Detective'])

      c4 = channels.fetch('Channel 4 London HD')
      expect(c4.dig('now', 'title')).to eq('Big Film')
      expect(c4.fetch('next').map { it.fetch('title') }).to eq(['After Film', 'Night Show'])

      five = channels.fetch('5 HD')
      expect(five.dig('now', 'title')).to eq('Vet Show')
      expect(five.fetch('next')).to eq([])
    end

    it 'degrades to an error payload when the EPG fetch fails' do
      [
        { label: 'server error', answer: { status: 500 } },
        { label: 'empty body', answer: { body: '' } },
        { label: 'connection reset', answer: { error: :reset } },
      ].each do |mode|
        run = trmnl.transform(mocks: { 'https://raw.githubusercontent.com/dp247/Freeview-EPG/*' => mode[:answer] })

        expect(run.error).to be_nil, mode[:label]
        expect(run.data).to include('channels' => [], 'error' => 'epg_unavailable'), mode[:label]
      end
    end
  end
end
