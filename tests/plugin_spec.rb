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
  let(:custom_fields) { { 'channels' => 'BBC One, ITV1, Channel 4, 5', 'programmes' => 'qi, film' } }

  def with_env(changes)
    old = changes.to_h { |key, _| [key, ENV[key]] }
    changes.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| value ? ENV[key] = value : ENV.delete(key) }
  end

  # Every view on TRMNL's devices, a failing API and every select option, checked for page errors and leaked values.
  it_behaves_like 'a publishable recipe'

  # A picture of the full view, compared pixel for pixel on every run. Record it once with
  # `trmnlp test --update` (or the workflow's update_snapshots run) and commit tests/snapshots.
  #
  # it 'looks as it did' do
  #   expect(trmnl.render(mocks:, custom_fields:)).to match_snapshot
  # end

  # Europe/Ljubljana (the .trmnlp.yml time_zone) is UTC+1 on the frozen clock, so the
  # rendered times below are one hour ahead of the EPG's UK times.
  let(:now) { '2030-01-02T20:30:00Z' }

  describe 'full view' do
    it 'lists every chosen channel with now and next in local time' do
      screen = trmnl.render(view: 'full', now:, mocks:,
        custom_fields: { 'channels' => 'bbc one, itv 1, channel-4, 5' })

      expect(screen).to have_text('BBC One East HD').and have_text('Evening News')
        .and have_text('Drama Hour')
        .and have_text('22:00').and have_text('Late Film')
        .and have_text('ITV1 Central (West) HD').and have_text('Midweek Quiz')
        .and have_text('Channel 4 London HD').and have_text('Big Film')
        .and have_text('22:30').and have_text('5 HD').and have_text('Vet Show')
    end

    it 'shows the channel image beside the now programme, with no now times' do
      screen = trmnl.render(view: 'full', now:, mocks:, custom_fields: { 'channels' => 'bbc one' })

      expect(screen).to have_selector('img.image--adaptive[src^="data:image/png;base64,"]')
        .and have_text('Evening News')
        .and have_no_text('21:00–22:00')
    end

    it 'shows a setup hint when no channels are configured' do
      screen = trmnl.render(view: 'full', now:, mocks:, custom_fields: {})

      expect(screen).to have_text('No channels chosen')
        .and have_text('comma-separated list of channel names')
        .and have_no_text('Guide unavailable')
    end

    it 'shows an unavailable chosen channel under the name as entered' do
      screen = trmnl.render(view: 'full', now:, mocks:, custom_fields: { 'channels' => 'Dave, bbc one' })

      expect(screen).to have_text('Dave').and have_text('Unavailable')
        .and have_text('BBC One East HD')
    end

    it 'shows the guide-unavailable state when the EPG cannot be fetched or parsed' do
      screen = trmnl.render(view: 'full', now:, mocks: { '*' => { status: 500 } })

      expect(screen).to have_text('Guide unavailable')
        .and have_text('TV listings could not be fetched or read')
        .and have_no_text('Evening News')
        .and have_no_text('QI (XL)')
    end

    it 'shows each followed programme with its next airing, in local time' do
      screen = trmnl.render(view: 'full', now:, mocks:, custom_fields: { 'programmes' => 'film, qi' })

      expect(screen).to have_text('Big Film').and have_text('Channel 4 London HD')
        .and have_text('21:00–22:30')
        .and have_text('QI (XL)').and have_text('BBC Two London HD')
        .and have_text('22:30–23:00')
    end

    it 'shows next programmes alongside followed ones' do
      screen = trmnl.render(view: 'full', now:, mocks:,
        custom_fields: { 'channels' => 'bbc one', 'programmes' => 'film, qi' })

      expect(screen).to have_text('QI (XL)').and have_text('Evening News')
        .and have_text('Drama Hour')
    end

    it 'shows a not-scheduled state for a followed programme with nothing upcoming' do
      screen = trmnl.render(view: 'full', now:, mocks:, custom_fields: { 'programmes' => 'taskmaster' })

      expect(screen).to have_text('taskmaster').and have_text('Not scheduled')
    end

    it 'keeps local times stable whatever timezone the host renders in' do
      with_env('TZ' => 'Europe/Ljubljana') do
        screen = trmnl.render(view: 'full', now:, mocks:, custom_fields: { 'channels' => 'bbc one' })

        expect(screen).to have_text('22:00').and have_text('23:00').and have_no_text('00:00')
      end
    end
  end

  describe 'transform' do
    it 'reads the chosen channels and shows the EPG display names' do
      run = trmnl.transform(now:, mocks:, custom_fields: { 'channels' => 'bbc one, itv1, channel 4, 5' })

      expect(run.error).to be_nil
      expect(run.requests.map { it[:url] }).to include(a_string_including('dp247/Freeview-EPG'))
      expect(run.data.fetch('channels').map { it.fetch('name') }).to eq(
        ['BBC One East HD', 'ITV1 Central (West) HD', 'Channel 4 London HD', '5 HD']
      )
    end

    it 'carries each channel icon through as its image' do
      run = trmnl.transform(now:, mocks:, custom_fields: { 'channels' => 'bbc one, channel 4, dave' })
      channels = run.data.fetch('channels').to_h { [it.fetch('name'), it] }

      expect(channels.fetch('BBC One East HD').fetch('image')).to start_with('data:image/png;base64,')
      expect(channels.fetch('Channel 4 London HD')).to include('image' => nil)
      expect(channels.fetch('dave')).to include('image' => nil)
    end

    it 'matches a chosen name ignoring case, whitespace and punctuation' do
      run = trmnl.transform(now:, mocks:, custom_fields: { 'channels' => '  BBC-One! , Channel4 ' })

      expect(run.data.fetch('channels').map { it.fetch('name') }).to eq(
        ['BBC One East HD', 'Channel 4 London HD']
      )
    end

    it 'reports a chosen channel with no EPG match as unavailable, under the name as entered' do
      run = trmnl.transform(now:, mocks:, custom_fields: { 'channels' => 'Dave, bbc one' })
      channels = run.data.fetch('channels')

      expect(channels.first).to include('name' => 'Dave', 'unavailable' => true, 'now' => nil, 'next' => [])
      expect(channels.last.fetch('name')).to eq('BBC One East HD')
    end

    it 'lists nothing when the channels field is empty' do
      run = trmnl.transform(now:, mocks:, custom_fields: { 'channels' => ' , ' })

      expect(run.data.fetch('channels')).to eq([])
      expect(run.error).to be_nil
    end

    it 'picks Now and the next two programmes per channel, as UTC ISO start/end' do
      run = trmnl.transform(now: '2030-01-02T20:30:00Z', mocks:,
        custom_fields: { 'channels' => 'BBC One, ITV1, Channel 4, 5' })
      channels = run.data.fetch('channels').to_h { [it.fetch('name'), it] }

      bbc = channels.fetch('BBC One East HD')
      expect(bbc.dig('now', 'title')).to eq('Evening News')
      expect(bbc.dig('now', 'start')).to eq('2030-01-02T20:00:00+00:00')
      expect(bbc.dig('now', 'end')).to eq('2030-01-02T21:00:00+00:00')
      expect(bbc.fetch('next').map { it.values_at('title', 'start', 'end') }).to eq([
        ['Drama Hour', '2030-01-02T21:00:00+00:00', '2030-01-02T22:00:00+00:00'],
        ['Late Film', '2030-01-02T22:00:00+00:00', '2030-01-02T22:30:00+00:00'],
      ])

      itv = channels.fetch('ITV1 Central (West) HD')
      expect(itv.fetch('now')).to be_nil
      expect(itv.fetch('next').map { it.fetch('title') }).to eq(['Midweek Quiz', 'Detective'])
      expect(itv.dig('next', 0, 'start')).to eq('2030-01-02T20:45:00+00:00')

      c4 = channels.fetch('Channel 4 London HD')
      expect(c4.dig('now', 'title')).to eq('Big Film')
      expect(c4.dig('now', 'end')).to eq('2030-01-02T21:30:00+00:00')
      expect(c4.fetch('next').map { it.fetch('title') }).to eq(['After Film', 'Night Show'])

      five = channels.fetch('5 HD')
      expect(five.dig('now', 'title')).to eq('Vet Show')
      expect(five.fetch('next')).to eq([])
    end

    it 'finds a followed name on any channel, matching case-insensitively' do
      run = trmnl.transform(now: '2030-01-02T20:30:00Z', mocks:, custom_fields: { 'programmes' => ' QI ' })

      expect(run.data.fetch('followed')).to eq([{
        'query' => 'QI', 'title' => 'QI (XL)', 'channel' => 'BBC Two London HD',
        'start' => '2030-01-02T21:30:00+00:00', 'end' => '2030-01-02T22:00:00+00:00',
      }])
    end

    it 'picks the earliest upcoming airing per followed name, across channels' do
      run = trmnl.transform(now: '2030-01-02T20:30:00Z', mocks:, custom_fields: { 'programmes' => 'film, news' })
      followed = run.data.fetch('followed')

      expect(followed.map { it.fetch('title') }).to eq(['Big Film', 'Evening News'])
      expect(followed.first.values_at('channel', 'start', 'end')).to eq(
        ['Channel 4 London HD', '2030-01-02T20:00:00+00:00', '2030-01-02T21:30:00+00:00']
      )
      expect(followed.last.values_at('channel', 'start', 'end')).to eq(
        ['BBC One East HD', '2030-01-02T20:00:00+00:00', '2030-01-02T21:00:00+00:00']
      )
    end

    it 'reports a followed name with nothing upcoming as not scheduled' do
      run = trmnl.transform(now: '2030-01-02T20:30:00Z', mocks:, custom_fields: { 'programmes' => 'taskmaster' })

      expect(run.data.fetch('followed')).to eq([{
        'query' => 'taskmaster', 'title' => nil, 'channel' => nil, 'start' => nil, 'end' => nil,
      }])
    end

    it 'follows nothing when the programmes field is empty' do
      run = trmnl.transform(now: '2030-01-02T20:30:00Z', mocks:, custom_fields: { 'programmes' => ' , ' })

      expect(run.data.fetch('followed')).to eq([])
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
