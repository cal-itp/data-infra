import errno
import gzip
import json
from pathlib import Path
from unittest.mock import Mock

import pendulum
import pytest
from google.transit import gtfs_realtime_pb2
from scripts import gtfs_rt_parser as rt


def message(entity_id=None, header=True):
    feed = gtfs_realtime_pb2.FeedMessage()
    if header:
        feed.header.gtfs_realtime_version = "2.0"
    if entity_id:
        feed.entity.add(id=entity_id).vehicle.SetInParent()
    return feed.SerializePartialToString()


@pytest.fixture
def parse_batch(monkeypatch, tmp_path):
    monkeypatch.setattr(rt.tempfile, "tempdir", str(tmp_path))
    # The production timestamp includes colons, which Windows paths disallow.
    monkeypatch.setattr(
        rt.GTFSRTFeedExtract, "timestamped_filename", property(lambda x: x.filename)
    )
    hour = pendulum.datetime(2025, 1, 1)
    rows, outcomes = [], []

    def put(source, destination):
        with gzip.open(source, "rt") as f:
            rows.extend(json.loads(line) for line in f)

    def save(self, fs, content, exclude):
        outcomes.extend(json.loads(line) for line in content.splitlines())

    def run(payloads, verbose=False, kind=rt.GTFSFeedType.vehicle_positions):
        config = rt.GTFSDownloadConfig(
            url="https://example.invalid/feed?token=synthetic-secret", feed_type=kind
        )
        files = [
            rt.GTFSRTFeedExtract(
                filename=f"feed{i}", ts=hour, config=config, response_code=200
            )
            for i in range(len(payloads))
        ]

        def get(rpath, lpath):
            assert len(lpath) == len(payloads)
            for path, data in zip(lpath, payloads):
                Path(path).parent.mkdir(exist_ok=True)
                Path(path).write_bytes(data)

        fs = Mock()
        fs.get.side_effect = get
        fs.put.side_effect = put
        monkeypatch.setattr(rt, "get_fs", lambda: fs)
        monkeypatch.setattr(
            rt.FeedStorage,
            "get_hour",
            lambda *a, **kw: rt.HourlyFeedFiles(files, [], []),
        )
        monkeypatch.setattr(rt.GTFSRTJobResult, "save_content", save)
        rt.main(
            rt.RTProcessingStep.parse,
            kind,
            hour,
            verbose=verbose,
            base64url=config.base64_encoded_url,
        )
        if not payloads:
            assert not fs.mock_calls
            assert not outcomes
        return rows, outcomes

    return run


def test_bad_extracts_do_not_discard_good_rows(parse_batch, capsys):
    rows, outcomes = parse_batch(
        [message("first"), b"", b"\xff", message("bad", False), message("last")]
    )
    assert [row["id"] for row in rows] == ["first", "last"]
    assert [o["success"] for o in outcomes] == [True, False, False, False, True]
    assert all(o["exception"] for o in outcomes[1:4])
    assert "Skipping " not in capsys.readouterr().err


def test_cleanup(parse_batch, tmp_path):
    parse_batch([message("ok")])
    assert not list(tmp_path.iterdir())


def test_zero_input(parse_batch):
    assert parse_batch([]) == ([], [])


def test_header_only_and_invalid(parse_batch):
    rows, outcomes = parse_batch([message(), b"", b"\xff"])
    assert rows == []
    assert [o["success"] for o in outcomes] == [True, False, False]


def test_cleanup_race(parse_batch, tmp_path, monkeypatch):
    cleanup = rt.tempfile.TemporaryDirectory.cleanup
    attempts = []

    def busy_once(directory):
        attempts.append(directory.name)
        if len(attempts) == 1:
            raise OSError(errno.ENOTEMPTY, "directory not empty")
        cleanup(directory)

    monkeypatch.setattr(rt.tempfile.TemporaryDirectory, "cleanup", busy_once)
    rows, outcomes = parse_batch([message("ok")])
    assert rows[0]["id"] == "ok"
    assert outcomes[0]["success"]
    assert len(attempts) == 2
    assert not list(tmp_path.iterdir())


def test_all_invalid(parse_batch):
    rows, outcomes = parse_batch([b"", b"\xff", message("bad", False)])
    assert not rows
    assert [o["success"] for o in outcomes] == [False] * 3


def test_verbose_does_not_log_feed_url(parse_batch, capsys):
    parse_batch([message(), b"", message("ok")], verbose=True)
    out, err = capsys.readouterr()
    assert err.count("Skipping ") == 1
    for value in ("example.invalid", "synthetic-secret", "aHR0cHM6"):
        assert value not in out + err


def test_optional_and_required_fields(parse_batch):
    feed = gtfs_realtime_pb2.FeedMessage()
    feed.header.gtfs_realtime_version = "2.0"
    feed.header.incrementality = gtfs_realtime_pb2.FeedHeader.DIFFERENTIAL
    feed.entity.add(id="deleted", is_deleted=True)
    deleted = feed.SerializeToString()
    feed.entity.add(id="partial").vehicle.position.latitude = 1
    rows, outcomes = parse_batch([deleted, feed.SerializePartialToString()])
    assert [o["success"] for o in outcomes] == [True, False]
    assert [row["id"] for row in rows] == ["deleted"]


@pytest.mark.parametrize(
    "kind", [rt.GTFSFeedType.trip_updates, rt.GTFSFeedType.service_alerts]
)
def test_normal_feeds(parse_batch, kind):
    feed = gtfs_realtime_pb2.FeedMessage()
    feed.header.gtfs_realtime_version = "2.0"
    entity = feed.entity.add(id="ok")
    if kind == rt.GTFSFeedType.trip_updates:
        entity.trip_update.trip.trip_id = "trip"
    else:
        entity.alert.informed_entity.add(route_id="route")
        entity.alert.header_text.translation.add(text="Temporary change")
        entity.alert.description_text.translation.add(text="Stop closed")
    rows, outcomes = parse_batch([feed.SerializeToString()], kind=kind)
    assert rows[0]["id"] == "ok"
    assert outcomes[0]["success"]


def test_download_error_is_fatal_and_redacted(parse_batch, monkeypatch, capsys):
    def fail(*args, **kwargs):
        raise OSError("https://example.invalid/feed?token=synthetic-secret")

    monkeypatch.setattr(rt.ParseProcessor, "process", fail)
    with pytest.raises(AssertionError, match="0 outcomes from 1"):
        parse_batch([message("ok")], verbose=True)
    out, err = capsys.readouterr()
    assert "OSError" in err
    for value in ("example.invalid", "synthetic-secret", "aHR0cHM6"):
        assert value not in out + err
