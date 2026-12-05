import argparse, hashlib, importlib.util, json, os, subprocess, tempfile
from pathlib import Path


def check(condition, message):
    if not condition:
        raise AssertionError(message)

prefix='''const HostLab := preload("res://src/learning/jolt_training_host.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const CAR_IDS := ["car.sparrow", "car.comet", "car.slidewinder"]
var _lab_host: JoltTrainingHost
var _lab_bridge: RaceTrainingBridge
var _lab_scene: CourseSceneBaker.SceneDescription
'''
branch='''\tif request is Dictionary:
\t\tvar kind := str(request.get("type", ""))
\t\tvar request_id := int(request.get("id", 0))
\t\tif kind == "lab_reset":
\t\t\tif _lab_host == null:
\t\t\t\tvar course := _build_course()
\t\t\t\tif not course.get("ok", false):
\t\t\t\t\treturn {"id": request_id, "ok": false, "error": "course_failed"}
\t\t\t\tvar candidate_scene: CourseSceneBaker.SceneDescription = course["scene"]
\t\t\t\tvar configured := _configure_bridge(candidate_scene.progress)
\t\t\t\tif not configured.get("ok", false):
\t\t\t\t\treturn {"id": request_id, "ok": false, "error": "configuration_failed"}
\t\t\t\t_lab_scene = candidate_scene
\t\t\t\t_lab_bridge = configured["bridge"]
\t\t\t\t_lab_host = HostLab.new()
\t\t\tvar result: Dictionary
\t\t\tif _lab_host.is_ready():
\t\t\t\tresult = await _lab_host.reset(73)
\t\t\telse:
\t\t\t\tresult = await _lab_host.setup(self, _lab_bridge, _lab_scene, 73)
\t\t\treturn {"id": request_id, "ok": result.get("ok", false), "body_count": result.get("body_count", 0)}
\t\tif kind == "lab_query":
\t\t\tif _lab_host == null or not _lab_host.is_ready():
\t\t\t\treturn {"id": request_id, "ok": false, "error": "not_ready"}
\t\t\tvar snap := _lab_host.snapshot()
\t\t\treturn {"id": request_id, "ok": true, "ticks": snap.get("logical_ticks", -1), "digest": snap.get("state_digest", "")}
\t\tif kind == "lab_step":
\t\t\tif _lab_host == null or not _lab_host.is_ready():
\t\t\t\treturn {"id": request_id, "ok": false, "error": "not_ready"}
\t\t\tvar result := _lab_host.decide([0.0, 1.0, -1.0, -1.0])
\t\t\treturn {"id": request_id, "ok": result.get("ok", false), "ticks": result.get("consumed_ticks", -1)}
\t\tif kind == "shutdown" and _lab_host != null:
\t\t\t_lab_host.shutdown()
'''


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--project',required=True,type=Path)
    parser.add_argument('--scratch-parent',required=True,type=Path)
    parser.add_argument('--godot',required=True,type=Path)
    args=parser.parse_args()
    project=args.project.resolve(strict=True)
    parent=args.scratch_parent.resolve(strict=True)
    godot=args.godot.resolve(strict=True)
    if not (project/'project.godot').is_file() or (project/'.git').exists(): raise ValueError('expected disposable source snapshot')
    if not parent.is_dir() or parent == project or project in parent.parents: raise ValueError('scratch must be outside source')
    version=subprocess.run([str(godot),'--version'],text=True,capture_output=True,timeout=15,check=True)
    if version.stdout.strip()!='4.7.2.stable.official.ed1daf0bf': raise ValueError('unexpected engine version')
    lab=project/'tools/learning_transport_lab/test_polling.py'
    spec=importlib.util.spec_from_file_location('polling_lab',lab)
    module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    source=project/'tools/learning_pilot/bridge_transport.gd'
    digest=hashlib.sha256(source.read_bytes()).hexdigest()
    validator=(project/'tools/jolt_training_host_lab/validate_jolt_training_host.gd').read_text()
    methods=validator[validator.index('func _build_course() -> Dictionary:'):validator.index('func _without_collision(')]
    text=source.read_text(); anchor='func _handle(request: Variant) -> Dictionary:\n'
    check(text.count(anchor)==1, 'handler seam missing or ambiguous')
    check(text.count('const Fixture :=')==1, 'fixture seam missing or ambiguous')
    check(text.count('if _shutdown or _request_pending:')==1, 'guard seam missing or ambiguous')
    text=text.replace(anchor,anchor+branch)+ '\n'+methods
    text=text.replace('const Fixture :=',prefix+'\nconst Fixture :=',1)
    with tempfile.TemporaryDirectory(prefix='jolt-dispatch-',dir=parent) as task_name:
        task=Path(task_name)
        for mode in ('guarded','unguarded'):
            variant=text if mode=='guarded' else text.replace('if _shutdown or _request_pending:','if _shutdown:')
            fd,name=tempfile.mkstemp(prefix='jolt_transport_probe_',suffix='.gd',dir=source.parent)
            script=Path(name)
            try:
                with os.fdopen(fd,'w') as f: f.write(variant)
                e=module.Engine(project,godot,script,task/(mode+'.jsonl'))
                try:
                    messages=[{'id':1,'type':'lab_reset'},{'id':2,'type':'lab_query'},
                              {'id':3,'type':'lab_step'},{'id':4,'type':'lab_query'}]
                    e.append((''.join(json.dumps(row)+'\n' for row in messages)).encode())
                    rows=[e.response(60) for _ in range(4)]
                    print(mode, rows,flush=True)
                    if mode=='guarded':
                        check([r['id'] for r in rows]==[1,2,3,4] and all(r['ok'] for r in rows), repr(rows))
                        check(rows[0]['body_count']==8 and rows[1]['ticks']==0 and rows[2]['ticks']==12 and rows[3]['ticks']==12, repr(rows))
                    else: check([r['id'] for r in rows] != [1,2,3,4] and any(r.get('error')=='not_ready' for r in rows), repr(rows))
                    check(e.request({'id':5,'type':'shutdown'})['ok'], 'shutdown failed')
                    check(e.process.wait(timeout=5)==0, 'engine exit was not zero')
                    e.no_engine_errors()
                finally: e.close()
            finally: script.unlink(missing_ok=True)
    check(hashlib.sha256(source.read_bytes()).hexdigest()==digest, 'source changed during test')
    print('ASYNC_JOLT_DISPATCH_PASS eight_bodies guarded_order unguarded_overtakes source_sha256='+digest,flush=True)


if __name__ == '__main__':
    main()
