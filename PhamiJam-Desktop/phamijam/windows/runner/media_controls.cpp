#include "media_controls.h"

#include <SystemMediaTransportControlsInterop.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <atomic>
#include <chrono>
#include <optional>
#include <string>

namespace {

namespace wf = winrt::Windows::Foundation;
namespace wm = winrt::Windows::Media;
namespace ws = winrt::Windows::Storage;
namespace wss = winrt::Windows::Storage::Streams;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr char kChannelName[] = "phamijam/media_controls";

enum ButtonCode : WPARAM {
  kPlay = 1,
  kPause,
  kNext,
  kPrevious,
  kStop,
  kSeek, 
};

const EncodableValue* Find(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(key));
  return it == map.end() ? nullptr : &it->second;
}

std::string GetString(const EncodableMap& map, const char* key) {
  const auto* value = Find(map, key);
  if (value == nullptr) return {};
  if (const auto* text = std::get_if<std::string>(value)) return *text;
  return {};
}

int64_t GetInt(const EncodableMap& map, const char* key) {
  const auto* value = Find(map, key);
  if (value == nullptr) return 0;
  if (const auto* number = std::get_if<int32_t>(value)) return *number;
  if (const auto* number = std::get_if<int64_t>(value)) return *number;
  return 0;
}

bool GetBool(const EncodableMap& map, const char* key) {
  const auto* value = Find(map, key);
  if (value == nullptr) return false;
  if (const auto* flag = std::get_if<bool>(value)) return *flag;
  return false;
}

wf::TimeSpan Millis(int64_t ms) {
  return std::chrono::duration_cast<wf::TimeSpan>(
      std::chrono::milliseconds(ms < 0 ? 0 : ms));
}

}

struct MediaControls::Impl {
  HWND window = nullptr;
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
  wm::SystemMediaTransportControls smtc{nullptr};
  winrt::event_token button_token{};
  winrt::event_token seek_token{};

  std::shared_ptr<std::atomic<uint64_t>> generation =
      std::make_shared<std::atomic<uint64_t>>(0);
  std::wstring shown_metadata_key;

  void Attach() {
    try {
      auto interop = winrt::get_activation_factory<
          wm::SystemMediaTransportControls,
          ISystemMediaTransportControlsInterop>();
      wm::SystemMediaTransportControls controls{nullptr};
      winrt::check_hresult(interop->GetForWindow(
          window, winrt::guid_of<wm::SystemMediaTransportControls>(),
          winrt::put_abi(controls)));
      smtc = controls;
    } catch (const winrt::hresult_error& error) {
      OutputDebugStringW((L"[media_controls] unavailable: " +
                          std::wstring(error.message()) + L"\n")
                             .c_str());
      smtc = nullptr;
      return;
    }

    smtc.IsEnabled(false);
    smtc.IsPlayEnabled(true);
    smtc.IsPauseEnabled(true);
    smtc.IsStopEnabled(false);
    smtc.PlaybackStatus(wm::MediaPlaybackStatus::Closed);

    const HWND target = window;
    button_token = smtc.ButtonPressed(
        [target](const wm::SystemMediaTransportControls&,
                 const wm::SystemMediaTransportControlsButtonPressedEventArgs&
                     args) {
          WPARAM code = 0;
          switch (args.Button()) {
            case wm::SystemMediaTransportControlsButton::Play:
              code = kPlay;
              break;
            case wm::SystemMediaTransportControlsButton::Pause:
              code = kPause;
              break;
            case wm::SystemMediaTransportControlsButton::Next:
              code = kNext;
              break;
            case wm::SystemMediaTransportControlsButton::Previous:
              code = kPrevious;
              break;
            case wm::SystemMediaTransportControlsButton::Stop:
              code = kStop;
              break;
            default:
              return;
          }
          ::PostMessageW(target, MediaControls::kButtonMessage, code, 0);
        });
    seek_token = smtc.PlaybackPositionChangeRequested(
        [target](const wm::SystemMediaTransportControls&,
                 const wm::PlaybackPositionChangeRequestedEventArgs& args) {
          const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                              args.RequestedPlaybackPosition())
                              .count();
          ::PostMessageW(target, MediaControls::kButtonMessage, kSeek,
                         static_cast<LPARAM>(ms));
        });
  }

  void Detach() {
    generation->fetch_add(1);
    if (!smtc) return;
    try {
      smtc.ButtonPressed(button_token);
      smtc.PlaybackPositionChangeRequested(seek_token);
      smtc.DisplayUpdater().ClearAll();
      smtc.IsEnabled(false);
    } catch (const winrt::hresult_error&) {
    }
    smtc = nullptr;
  }

  void Clear() {
    generation->fetch_add(1);
    shown_metadata_key.clear();
    auto updater = smtc.DisplayUpdater();
    updater.ClearAll();
    updater.Update();
    smtc.PlaybackStatus(wm::MediaPlaybackStatus::Closed);
    smtc.IsEnabled(false);
  }

  void Update(const EncodableMap& args) {
    const auto title = winrt::to_hstring(GetString(args, "title"));
    if (title.empty()) {
      Clear();
      return;
    }
    const auto artist = winrt::to_hstring(GetString(args, "artist"));
    const auto album = winrt::to_hstring(GetString(args, "album"));
    const auto artwork = winrt::to_hstring(GetString(args, "artwork"));

    smtc.IsEnabled(true);
    smtc.IsNextEnabled(GetBool(args, "canNext"));
    smtc.IsPreviousEnabled(GetBool(args, "canPrevious"));
    smtc.PlaybackStatus(GetBool(args, "playing")
                            ? wm::MediaPlaybackStatus::Playing
                            : wm::MediaPlaybackStatus::Paused);

    const std::wstring key = std::wstring(title) + L"\x1f" + artist.c_str() +
                             L"\x1f" + album.c_str() + L"\x1f" +
                             artwork.c_str();
    if (key != shown_metadata_key) {
      shown_metadata_key = key;
      ShowMetadata(title, artist, album, artwork);
    }

    const int64_t duration_ms = GetInt(args, "durationMs");
    wm::SystemMediaTransportControlsTimelineProperties timeline;
    timeline.StartTime(Millis(0));
    timeline.MinSeekTime(Millis(0));
    timeline.EndTime(Millis(duration_ms));
    timeline.MaxSeekTime(Millis(duration_ms));
    timeline.Position(Millis(GetInt(args, "positionMs")));
    smtc.UpdateTimelineProperties(timeline);
  }

  void ShowMetadata(const winrt::hstring& title, const winrt::hstring& artist,
                    const winrt::hstring& album,
                    const winrt::hstring& artwork) {
    const uint64_t my_generation = generation->fetch_add(1) + 1;
    auto updater = smtc.DisplayUpdater();
    updater.ClearAll();
    updater.Type(wm::MediaPlaybackType::Music);
    auto music = updater.MusicProperties();
    music.Title(title);
    music.Artist(artist);
    music.AlbumTitle(album);

    const std::wstring_view source = artwork;
    if (source.rfind(L"http://", 0) == 0 || source.rfind(L"https://", 0) == 0) {
      updater.Thumbnail(
          wss::RandomAccessStreamReference::CreateFromUri(wf::Uri(artwork)));
    } else if (!source.empty()) {
      auto controls = smtc;
      auto current = generation;
      ws::StorageFile::GetFileFromPathAsync(artwork).Completed(
          [controls, current, my_generation](
              const wf::IAsyncOperation<ws::StorageFile>& operation,
              wf::AsyncStatus status) {
            if (status != wf::AsyncStatus::Completed) return;
            if (current->load() != my_generation) return;
            try {
              auto late_updater = controls.DisplayUpdater();
              late_updater.Thumbnail(
                  wss::RandomAccessStreamReference::CreateFromFile(
                      operation.GetResults()));
              late_updater.Update();
            } catch (const winrt::hresult_error&) {
            }
          });
    }
    updater.Update();
  }
};

MediaControls::MediaControls(flutter::BinaryMessenger* messenger, HWND window)
    : impl_(std::make_unique<Impl>()) {
  impl_->window = window;
  impl_->Attach();
  impl_->channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());

  Impl* impl = impl_.get();
  impl_->channel->SetMethodCallHandler(
      [impl](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        if (call.method_name() != "update") {
          result->NotImplemented();
          return;
        }
        if (!impl->smtc) {
          result->Success(EncodableValue(false));
          return;
        }
        const auto* args = std::get_if<EncodableMap>(call.arguments());
        try {
          if (args == nullptr) {
            impl->Clear();
          } else {
            impl->Update(*args);
          }
          result->Success(EncodableValue(true));
        } catch (const winrt::hresult_error& error) {
          result->Error("media_controls",
                        winrt::to_string(error.message()));
        }
      });
}

MediaControls::~MediaControls() {
  if (impl_->channel) impl_->channel->SetMethodCallHandler(nullptr);
  impl_->Detach();
}

void MediaControls::HandleButtonMessage(WPARAM wparam, LPARAM lparam) {
  if (!impl_->channel) return;
  const char* action = nullptr;
  switch (wparam) {
    case kPlay:
      action = "play";
      break;
    case kPause:
      action = "pause";
      break;
    case kNext:
      action = "next";
      break;
    case kPrevious:
      action = "previous";
      break;
    case kStop:
      action = "stop";
      break;
    case kSeek:
      action = "seek";
      break;
    default:
      return;
  }
  EncodableMap event{{EncodableValue("action"), EncodableValue(action)}};
  if (wparam == kSeek) {
    event[EncodableValue("positionMs")] =
        EncodableValue(static_cast<int64_t>(lparam));
  }
  impl_->channel->InvokeMethod(
      "button", std::make_unique<EncodableValue>(std::move(event)));
}
